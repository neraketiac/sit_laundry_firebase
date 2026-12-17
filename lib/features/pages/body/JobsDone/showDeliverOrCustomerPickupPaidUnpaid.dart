import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:laundry_firebase/core/utils/sharedMethods.dart';
import 'package:laundry_firebase/shared/widgets/jobdisplay/use_to_alter_job/conRemarks.dart';

import 'package:laundry_firebase/core/utils/sharedmethodsdatabase.dart';
import 'package:laundry_firebase/features/jobs/repository/jobmodel_repository.dart';
import 'package:laundry_firebase/core/global/variables.dart';
import 'package:laundry_firebase/shared/widgets/jobdisplay/use_to_display_job/visCustomerNameNoAutoComplete.dart';
import 'package:laundry_firebase/shared/widgets/jobdisplay/use_to_alter_job/visRiderPickup.dart';
import 'package:laundry_firebase/shared/widgets/jobdisplay/use_to_alter_job/visPaidUnPaid.dart';
import 'package:laundry_firebase/features/employees/models/employeemodel.dart';
import 'package:laundry_firebase/core/services/database_employee_current.dart';
import 'package:laundry_firebase/core/services/firebase_service.dart';

// ============ HELPER FUNCTION: Create Salary Correction ============
Future<void> recordSalaryCorrection({
  required BuildContext context,
  required String empName,
  required String empId,
  required int amount, // Negative for deduction
  required String remarks,
  required int jobId,
}) async {
  try {
    final employeeModel = EmployeeModel(
      empId: empId,
      empName: empName,
      docId: '',
      countId: 0,
      currentCounter: amount, // Negative for deduction
      currentStocks: 0,
      itemId: 1, // Salary code
      itemUniqueId: 1, // Salary payment/deduction
      itemName: 'Salary Correction',
      logDate: Timestamp.now(),
      logBy: empIdGlobal,
      remarks: '$remarks | JobId: $jobId',
      autoSalaryDate: null,
    );

    // Write to BOTH employee_curr and employee_hist (tandem)
    final databaseEmployeeCurrent = DatabaseEmployeeCurrent();
    await databaseEmployeeCurrent.addEmployeeCurr(employeeModel);
  } catch (e) {
    debugPrint('Error recording salary correction: $e');
    rethrow;
  }
}

void showDeliverOrCustomerPickupPaidUnpaid(
    BuildContext context, JobModelRepository jobRepo) {
  // Per-job skip toggle — local only, resets every time dialog opens
  bool skipSuppliesThisJob = false;
  bool useStaffSalaryDeduction = false;
  Future<void> saveButtonSetRepository() async {
    jobRepo.currentEmpId = empIdGlobal;

    // Capture old paidCashAmount BEFORE sync overwrites it
    final previousPaidCash = jobRepo.paidCashAmount;

    jobRepo.syncSelectedToRepoMin(jobRepo);

    if (jobRepo.paidCash || (jobRepo.paidGCash && jobRepo.paidGCashVerified)) {
      if (!useAdminTimestampDateD) {
        adminTimestampDateD = Timestamp.now();
      }
      jobRepo.paidD = adminTimestampDateD;
    }

    jobRepo.paymentReceivedBy = empIdGlobal;

    final insertingMarker =
        '- for job [Job Supplies ${jobRepo.paidCashAmount} ${DateFormat('MMM d hh:mm a').format(DateTime.now())} #${jobRepo.jobModelData.jobId}]';

    // ============ STAFF SALARY DEDUCTION LOGIC ============
    // Handle staff salary deduction if enabled, regardless of payment method
    if (useStaffSalaryDeduction &&
        isAdmin &&
        jobRepo.customerName.isNotEmpty &&
        empNameToId.containsKey(jobRepo.customerName)) {
      // Check if customer is actually a staff/employee
      final staffEmpId = empNameToId[jobRepo.customerName];
      if (staffEmpId != null) {
        // If no payment method selected and staff deduction is enabled, treat as cash = 0
        // Otherwise, use the actual cash amount from input
        final currentPaidCash = (jobRepo.paidCash ||
                (useStaffSalaryDeduction &&
                    !jobRepo.paidCash &&
                    !jobRepo.paidGCash))
            ? (int.tryParse(
                    jobRepo.repoVarCashAmountVar.text.replaceAll(',', '')) ??
                0)
            : 0;

        final unpaidAmount = jobRepo.selectedFinalPrice - currentPaidCash;

        if (unpaidAmount > 0) {
          // Add remarks to job
          final salaryDeductionRemark =
              'Paid=$currentPaidCash, SalaryDeduct=$unpaidAmount';
          if (!jobRepo.remarks.contains(salaryDeductionRemark)) {
            jobRepo.selectedRemarksVar.text =
                '${jobRepo.selectedRemarksVar.text} $salaryDeductionRemark'
                    .trim();
            jobRepo.remarks = jobRepo.selectedRemarksVar.text;
          }

          // Create salary correction with negative value (deduction)
          try {
            await recordSalaryCorrection(
              context: context,
              empName: jobRepo.customerName,
              empId: staffEmpId,
              amount: -unpaidAmount, // Negative for deduction
              remarks: 'Job deduction: $salaryDeductionRemark',
              jobId: jobRepo.jobId,
            );
            debugPrint(
                'Salary correction created: -$unpaidAmount for ${jobRepo.customerName}');
          } catch (e) {
            debugPrint('Error creating salary correction: $e');
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Failed to create salary deduction: $e'),
                  backgroundColor: Colors.red,
                  duration: const Duration(seconds: 5),
                ),
              );
            }
            return;
          }

          // Mark job as fully paid
          jobRepo.paidCashAmount = jobRepo.selectedFinalPrice;
          jobRepo.unpaid = false; // Mark as paid

          // ⚠️ DO NOT set paidCash=true here - will be set after audit succeeds
          jobRepo.selectedPaidCash =
              true; // Keep selectedPaidCash for validation

          // AUTO-SKIP funds recording for staff salary deduction
          skipSuppliesThisJob = true;
        }
      }
    }
    // ============ END STAFF SALARY DEDUCTION LOGIC ============

    if (jobRepo.selectedPaidCash || jobRepo.paidCash) {
      final delta = jobRepo.paidCashAmount - previousPaidCash;

      // ========================================================================
      // ATOMIC TRANSACTION: AUDIT MUST SUCCEED BEFORE paidCash IS SET
      // ========================================================================
      if (delta > 0) {
        // Step 0: Prepare remarks with markers (before audit)
        if (!jobRepo.remarks.contains(insertingMarker)) {
          jobRepo.selectedRemarksVar.text =
              '${jobRepo.selectedRemarksVar.text} $insertingMarker'.trim();
          jobRepo.remarks = jobRepo.selectedRemarksVar.text;
        }

        if (skipSuppliesThisJob) {
          final skipRecordingRemark = 'Skip funds recording by $empIdGlobal';
          if (!jobRepo.remarks.contains('Skip funds recording')) {
            jobRepo.selectedRemarksVar.text =
                '${jobRepo.selectedRemarksVar.text} $skipRecordingRemark'
                    .trim();
            jobRepo.remarks = jobRepo.selectedRemarksVar.text;
          }
        }

        // ════════════════════════════════════════════════════════════════════
        // CRITICAL: Step 1 - RECORD AUDIT FIRST (MUST SUCCEED)
        // If this fails, paidCash will NOT be set to true
        // ════════════════════════════════════════════════════════════════════
        try {
          final cleanRemarks = jobRepo.selectedRemarksVar.text
              .replaceAll(insertingMarker, '')
              .trim();

          // Record audit to job database atomically
          await recordCashPaymentSuppliesOnly(
            context,
            jobRepo,
            delta,
            cleanRemarks,
            FirebaseService.jobsDoneFirestore,
            'SuppliesHist_Audit',
            skipSuppliesThisJob, // Pass skip flag - only skips supplies, not audit
          );
          debugPrint(
              '✅ Step 1 SUCCESS: Audit recorded atomically (skip=$skipSuppliesThisJob)');
        } catch (e) {
          // AUDIT FAILED - DO NOT PROCEED WITH PAYMENT SAVE
          debugPrint('❌ Step 1 FAILED: Audit recording failed: $e');
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content:
                    Text('❌ Audit recording failed - payment NOT recorded: $e'),
                backgroundColor: Colors.red,
                duration: const Duration(seconds: 5),
              ),
            );
          }
          // Reset paidCash flag and return - do NOT save job
          jobRepo.paidCash = false;
          jobRepo.selectedPaidCash = false;
          jobRepo.selectedRemarksVar.text = jobRepo.selectedRemarksVar.text
              .replaceAll(insertingMarker, '')
              .trim();
          jobRepo.remarks = jobRepo.selectedRemarksVar.text;
          return;
        }

        // ════════════════════════════════════════════════════════════════════
        // ONLY IF AUDIT SUCCEEDED: Set paidCash and proceed with job save
        // ════════════════════════════════════════════════════════════════════
        jobRepo.paidCash = true;

        // Step 2: Remove marker from remarks
        jobRepo.selectedRemarksVar.text = jobRepo.selectedRemarksVar.text
            .replaceAll(insertingMarker, '')
            .trim();
        jobRepo.remarks = jobRepo.selectedRemarksVar.text;

        // Step 3: Set requestForAdmin = true and save job with marker to Firestore
        jobRepo.requestForAdmin = true;
        try {
          await callDatabaseUpdateJob(context, jobRepo.jobModelData);
          debugPrint('✅ Step 3 SUCCESS: Job saved with requestForAdmin=true');
        } catch (e) {
          debugPrint('❌ Step 3 FAILED: $e');
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('Failed to update job payment'),
                backgroundColor: Colors.red,
              ),
            );
          }
          rethrow;
        }

        // Step 4: Set requestForAdmin = false and save job without marker to Firestore
        jobRepo.requestForAdmin = false;
        try {
          await callDatabaseUpdateJob(context, jobRepo.jobModelData);
          debugPrint(
              '✅ Step 4 SUCCESS: Job saved with requestForAdmin=false - PAYMENT COMPLETE');
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('✅ Payment recorded successfully with audit log'),
                backgroundColor: Colors.green,
                duration: Duration(seconds: 2),
              ),
            );
          }
        } catch (e) {
          debugPrint('❌ Step 4 FAILED: $e');
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('Failed to finalize payment'),
                backgroundColor: Colors.red,
              ),
            );
          }
        }
      }
    } else {
      // No paidCash, but might have paidGCash verified - just save the job
      try {
        await callDatabaseUpdateJob(context, jobRepo.jobModelData);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Payment updated successfully'),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 2),
            ),
          );
        }
      } catch (e) {
        debugPrint('Failed to update job: $e');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Failed to update payment'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  // syncRepoToSelectedSmall(jobRepo);
  jobRepo.syncRepoToSelectedMin(jobRepo);

  // Set "Nakuha na ni customer" checkbox to checked by default
  jobRepo.selectedIsCustomerPickedUp = true;

  showDialog(
    context: context,
    builder: (BuildContext context) {
      return StatefulBuilder(builder: (context, setState) {
        return AlertDialog(
          backgroundColor: Colors.lightBlue,
          contentPadding: const EdgeInsets.all(0),
          titlePadding: const EdgeInsets.only(
            top: 0,
            left: 5,
            right: 5,
            bottom: 0,
          ),
          actionsPadding: const EdgeInsets.symmetric(
            horizontal: 5,
            vertical: 5,
          ),
          title: Text(
            "Change Delivery",
            textAlign: TextAlign.center,
          ),
          content: SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: Container(
              padding: EdgeInsets.all(1.0),
              decoration: BoxDecoration(
                  border: Border.all(color: Colors.blueAccent, width: 2.0)),
              child: Form(
                //key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    visCustomerNameNoAutoComplete(context, jobRepo, false),
                    visPaidUnPaid(context, () => setState(() {}), jobRepo),
                    visRiderPickup(context, () => setState(() {}), jobRepo),
                    conRemarks(context, () => setState(() {}),
                        jobRepo.selectedRemarksVar),
                    // Admin-only: staff salary deduction toggle (only if CUSTOMER is a staff)
                    if (isAdmin &&
                        jobRepo.selectedCustomerId > 0 &&
                        empNameToId.containsKey(jobRepo.customerName))
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.red, width: 1.5),
                            borderRadius: BorderRadius.circular(4),
                            color: Colors.red.withValues(alpha: 0.1),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Staff Salary Deduction',
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.red),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Only input amount paid (Funds In), autocompute for remaining amount.',
                                      style: TextStyle(
                                          fontSize: 10, color: Colors.black54),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Deduct ₱${jobRepo.selectedFinalPrice - (int.tryParse(jobRepo.repoVarCashAmountVar.text.replaceAll(',', '')) ?? 0)} from ${jobRepo.customerName}\'s salary',
                                      style: const TextStyle(
                                          fontSize: 10, color: Colors.black54),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: useStaffSalaryDeduction,
                                activeThumbColor: Colors.red,
                                activeTrackColor:
                                    Colors.red.withValues(alpha: 0.5),
                                onChanged: (v) =>
                                    setState(() => useStaffSalaryDeduction = v),
                              ),
                            ],
                          ),
                        ),
                      ),
                    // Admin-only: per-job skip supplies toggle
                    if (isAdmin)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Skip Funds Recording',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.black87),
                            ),
                            Switch(
                              value: skipSuppliesThisJob,
                              activeThumbColor: Colors.orange,
                              onChanged: (v) =>
                                  setState(() => skipSuppliesThisJob = v),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // 👇 Bottom buttons
          actionsAlignment: MainAxisAlignment.end,
          actions: [
            TextButton(
              onPressed: () {
                setState(() {
                  // syncRepoToSelectedSmall(jobRepo);
                  //jobRepo.syncRepoToSelectedMin(jobRepo);
                });

                Navigator.pop(context); // close popup
              },
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.black),
              ),
            ),
            boxButtonElevated(
                context: context,
                label: 'Save',
                onPressed: () async {
                  if (jobRepo.selectedCustomerId == 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Please select customer name.')),
                    );
                    return false;
                  }

                  // Validate cash amount if selected OR staff salary deduction is enabled
                  if (jobRepo.selectedPaidCash ||
                      (useStaffSalaryDeduction &&
                          !jobRepo.selectedPaidCash &&
                          !jobRepo.selectedPaidGCash)) {
                    final currentAmount = int.tryParse(jobRepo
                            .repoVarCashAmountVar.text
                            .replaceAll(',', '')) ??
                        0;
                    final finalPrice = jobRepo.selectedFinalPrice;

                    // If already fully paid, cannot edit anymore
                    if (jobRepo.paidCashAmount >= finalPrice &&
                        currentAmount != jobRepo.paidCashAmount) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'This job is already fully paid. Cannot edit.',
                          ),
                          backgroundColor: Colors.red,
                        ),
                      );
                      return false;
                    }

                    // Check if amount is below current payment
                    if (jobRepo.paidCashAmount > 0 &&
                        currentAmount < jobRepo.paidCashAmount) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Amount cannot be less than current payment (₱${jobRepo.paidCashAmount})',
                          ),
                          backgroundColor: Colors.red,
                        ),
                      );
                      return false;
                    }
                  }

                  await saveButtonSetRepository();
                  return true;
                }),
          ],
        );
      });
    },
  );
}
