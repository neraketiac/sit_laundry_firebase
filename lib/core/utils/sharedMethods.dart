import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:laundry_firebase/app.dart';
import 'package:laundry_firebase/core/global/variables.dart';
import 'package:laundry_firebase/core/global/variables_all_codes.dart';
import 'package:laundry_firebase/features/items/models/otheritemmodel.dart';
import 'package:laundry_firebase/features/customers/models/customermodel.dart';
import 'package:laundry_firebase/features/jobs/models/jobmodel.dart';
import 'package:laundry_firebase/features/payments/models/gcashmodel.dart';
import 'package:laundry_firebase/core/constants/sharedConstantsFinal.dart';
import 'package:laundry_firebase/core/utils/sharedmethodsdatabase.dart';
import 'package:laundry_firebase/features/jobs/repository/jobmodel_repository.dart';
import 'package:laundry_firebase/features/items/repository/supplies_hist_repository.dart';
import 'package:laundry_firebase/features/items/models/suppliesmodelhist.dart';
import 'package:laundry_firebase/core/utils/firestore_handler.dart';
import 'package:laundry_firebase/core/services/firebase_service.dart';
import 'package:laundry_firebase/core/services/database_jobs.dart';
import 'package:laundry_firebase/features/employees/models/employeemodel.dart';
import 'package:laundry_firebase/core/services/database_employee_current.dart';

import 'package:flutter/foundation.dart';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

//SHARED METHODS ###########################################################

//########################################################################//
//                                                                        //
//                            FORMULAS                                    //
//                                                                        //
//########################################################################//

// 🔢 Price formatter
final formatter = NumberFormat.currency(
  locale: 'en_PH',
  symbol: '₱ ',
  decimalDigits: 2,
);

int get grandTotal {
  int total = 0;
  qtyMap.forEach((denom, qty) {
    total += denom * qty;
  });
  return total;
}

String showHowMany155or125Set(
    int total, bool bSeparate, JobModelRepository jobRepo) {
  if (jobRepo.addOn) {
    return '';
  } else {
//int base = pricePerSet;
    List<int> extras = [
      jobRepo.repoVarBasePriceAmount + tier1Increase,
      jobRepo.repoVarBasePriceAmount + tier2Increase
    ];

    // Base single
    if (total == jobRepo.repoVarBasePriceAmount) {
      return ' ${jobRepo.repoVarBasePriceAmount}';
    }

    // Extras alone
    if (extras.contains(total)) return ' $total';

    for (final extra in [0, ...extras]) {
      final remaining = total - extra;

      if (remaining <= 0) continue;
      if (remaining % jobRepo.repoVarBasePriceAmount != 0) continue;

      final multiplier = remaining ~/ jobRepo.repoVarBasePriceAmount;

      if (multiplier == 1 && extra == 0) {
        return ' ${jobRepo.repoVarBasePriceAmount}';
      }

      if (multiplier == 1 && extra != 0) {
        return ' ${jobRepo.repoVarBasePriceAmount}\n + $extra';
      }

      if (multiplier > 1 && extra == 0) {
        return ' (${jobRepo.repoVarBasePriceAmount} * $multiplier)';
      }

      if (multiplier > 1 && extra != 0) {
        if (bSeparate) {
          return ' (${jobRepo.repoVarBasePriceAmount} * $multiplier)\n + $extra';
        } else {
          return ' (${jobRepo.repoVarBasePriceAmount} * $multiplier) + $extra';
        }
      }
    }
  }

  // Fallback if it doesn't match the pattern
  return ' $total';
}

// 💰 Tiered price computation
int computeTotalPrice(double q, JobModelRepository jobRepo) {
  int counter = (q / 8).floor(); // how many full 8s
  counter = (counter == 0 ? 1 : counter);

  int remainingPrice = 0;

  if (q > 8) {
    double remaining = double.parse((q % 8).toStringAsFixed(1));
    if (remaining <= 0) {
      remainingPrice = 0;
    } else if (remaining > 0 && remaining <= 0.9) {
      remainingPrice = tier1Increase;
    } else if (remaining < jobRepo.maxPartial) {
      remainingPrice = tier2Increase;
    } else if (remaining >= jobRepo.maxPartial) {
      remainingPrice = jobRepo.repoVarBasePriceAmount;
    }
//    debugPrint('c=$counter rP=$remainingPrice r=$remaining');
  }

  return (counter * jobRepo.repoVarBasePriceAmount) + remainingPrice;
}

void showImagePreview(BuildContext context, String imageUrl) {
  showDialog(
    context: context,
    barrierColor: Colors.black87,
    builder: (_) {
      return Dialog(
        backgroundColor: Colors.transparent,
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: InteractiveViewer(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                imageUrl,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      );
    },
  );
}

Widget animatedPanel({
  required bool visible,
  required double width,
  required Widget child,
  required Color color,
}) {
  return AnimatedContainer(
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOutCubic,
    width: visible ? width : 0,
    child: ClipRect(
      child: SingleChildScrollView(
        scrollDirection: Axis.vertical,
        child: Container(
          constraints: BoxConstraints(
            minWidth: 0,
            maxWidth: width,
          ),
          color: color,
          padding: const EdgeInsets.all(8),
          child: child,
        ),
      ),
    ),
  );
}

String nameForSuppliesCurrent(int itemId, int itemUniqueId) {
  switch (itemId) {
    case menuOth977GCash:
      return " 997Gcash ";

    case menuDetWKL:
      return " Det WKL";

    case menuOthCashInOutFunds:
      return " Funds";

    default:
      return " ${getItemNameOnly(itemId, itemUniqueId)}";
  }
}

//########################################################################//
//                                                                        //
//                            BUTTONS                                     //
//                                                                        //
//########################################################################//

// 🔘 Reusable button
Widget boxButton({
  required String label,
  required VoidCallback? onTap,
  bool disabled = false,
}) {
  final color = disabled ? Colors.grey.shade400 : Colors.black54;
  final decoColor = disabled ? Colors.transparent : Colors.greenAccent;

  return InkWell(
    onTap: disabled ? null : onTap,
    borderRadius: BorderRadius.circular(6),
    child: Container(
      width: 42,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: decoColor,
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    ),
  );
}

Widget boxButtonOtherItems({
  required String label,
  required VoidCallback? onTap,
  bool disabled = false,
}) {
  final color = disabled ? Colors.grey.shade400 : Colors.black54;
  final decoColor = disabled ? Colors.transparent : Colors.pinkAccent[100];

  return InkWell(
    onTap: disabled ? null : onTap,
    borderRadius: BorderRadius.circular(6),
    child: Container(
      width: 42,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: decoColor,
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    ),
  );
}

// 🔘 Reusable button
Widget boxButton2label({
  required String label,
  required String label2,
  required bool boldLabel2,
  required VoidCallback? onTap,
  bool disabled = false,
}) {
  final color = disabled ? Colors.grey.shade400 : Colors.black54;
  final decoColor = disabled ? Colors.transparent : Colors.greenAccent;

  return InkWell(
    onTap: disabled ? null : onTap,
    borderRadius: BorderRadius.circular(6),
    child: Container(
      width: 52,
      height: 31,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: decoColor,
        border: Border.all(
          color: color,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: TextStyle(
                fontSize: (boldLabel2 ? 10 : 12),
                fontWeight: (boldLabel2 ? FontWeight.normal : FontWeight.bold),
              ),
            ),
            TextSpan(
              text: label2,
              style: TextStyle(
                  fontSize: (boldLabel2 ? 12 : 10),
                  fontWeight:
                      (boldLabel2 ? FontWeight.bold : FontWeight.normal)),
            ),
          ],
        ),
        textAlign: TextAlign.center,
      ),
    ),
  );
}

ElevatedButton boxButtonElevated({
  required BuildContext context,
  required String label,
  required Future<bool> Function()? onPressed,
  bool disabled = false,
}) {
  return ElevatedButton(
    onPressed: disabled || onPressed == null
        ? null
        : () async {
            // Show loading
            showDialog(
              context: context,
              barrierDismissible: false,
              builder: (_) => const Center(
                child: CircularProgressIndicator(),
              ),
            );

            bool success = false;

            try {
              success = await onPressed();
            } catch (e) {
              print(e);
            }

            // Close loading
            Navigator.of(context, rootNavigator: true).pop();

            // Close confirmation dialog ONLY if success
            if (success) {
              Navigator.of(context).pop(true);
            }
          },
    child: Text(label),
  );
}

//########################################################################//
//                                                                        //
//                            REPOS                                       //
//                                                                        //
//########################################################################//

String textJobStatus(JobModel jM) {
  if (jM.processStep == '') {
    if (jM.forSorting) return 'For Sorting';
    if (jM.riderPickup) return 'Rider Pickup';
  } else {
    if (jM.processStep == 'done' || jM.processStep == 'completed') {
      // Priority: Check what actually happened (pickup or delivery)
      // instead of just what was originally planned (riderPickup flag)

      if (jM.isDeliveredToCustomer) {
        // Customer received via rider/delivery
        return '🚲 delivered';
      } else if (jM.isCustomerPickedUp) {
        // Customer picked up themselves
        return '🛒 pickedup';
      } else if (jM.riderPickup) {
        // Originally marked for delivery but not completed yet
        return '🚲 for delivery';
      } else {
        // Originally marked for customer pickup but not completed yet
        return '🛒 wait customer';
      }
    } else {
      return jM.processStep;
    }
  }
  return 'no status';
}

/// Returns the relevant date string for the done/completed step.
/// Returns null if not applicable (queue/ongoing).
String? textDateDone(JobModel jM) {
  if (jM.processStep == '') {
    if (jM.forSorting || jM.riderPickup) {
      return DateFormat('MMM dd').format(jM.dateQ.toDate());
    }
    return null;
  }
  if (jM.processStep == 'done' || jM.processStep == 'completed') {
    return DateFormat('MMM dd').format(jM.dateD.toDate());
  }
  return null;
}

String textPricingSetupRemarksUnpaidRemakrs(JobModel jM) {
  String unpaidDetails = '';
  if (jM.unpaid) {
    if (jM.paidCash && jM.paidGCash) {
      if (jM.paidGCashverified) {
        unpaidDetails = 'KULANG Cash+GCash';
      } else {
        unpaidDetails = 'Cash+GCash PENDING';
      }
    } else if (jM.paidCash) {
      unpaidDetails = 'KULANG Cash';
    } else if (jM.paidGCash) {
      if (jM.paidGCashverified) {
        unpaidDetails = 'KULANG GCash';
      }
      // else {
      //   unpaidDetails = 'GCash PENDING';
      // }
    }
  }
  //return '${jM.pricingSetup} ${jM.remarks} $unpaidDetails';
  // if (jM.pricingSetup.trim().isEmpty &&
  //     jM.remarks.trim().isEmpty &&
  //     unpaidDetails.trim().isEmpty) {
  //   return '';
  // }

  return [
    jM.pricingSetup,
    jM.remarks,
    unpaidDetails,
  ].where((e) => e.trim().isNotEmpty).join(' ');
}

String displayCustomerName(String? name) {
  if (name == null || name.isEmpty) return '';
  return name.length > 12 ? name.substring(0, 12) : name;
}

IconData statusIcon(JobModel jM) {
  if (jM.forSorting) {
    return Icons.sort_by_alpha_outlined;
  }
  if (jM.riderPickup) {
    return Icons.delivery_dining;
  }
  return Icons.pause;
}

Color backGroundStatusColor(JobModel jM) {
  if (jM.forSorting) {
    return Colors.green.shade300;
  }
  if (jM.riderPickup) {
    return Colors.redAccent;
  }
  return Colors.grey;
}

String textBagDetails(JobModel jM) {
  final List<String> parts = [];

  if (jM.basket > 0) parts.add('${jM.basket}B');
  if (jM.ebag > 0) parts.add('${jM.ebag}E');
  if (jM.sako > 0) parts.add('${jM.sako}S');

  return parts.join(' ');
}

String textDetFabBleExtras(List<OtherItemModel> listItems) {
  final List<String> parts = [];

  /// 🔁 Group item names and count
  // if (jM.items != null && jM.items!.isNotEmpty) {
  final Map<String, int> itemCounts = {};

  // for (final item in jM.items!) {
  for (final item in listItems) {
    late String? name;
    if (item.itemGroup == groupOth) {
      name = itemNameAliases[item.itemUniqueId];
    } else {
      name = item.itemGroup.trim();
    }

    if (name == null || name.isEmpty) continue;

    itemCounts[name] = (itemCounts[name] ?? 0) + 1;
  }

  /// 🧾 Build display string
  itemCounts.forEach((name, count) {
    if (count > 1) {
      parts.add('$count-$name');
    } else {
      parts.add(name);
    }
  });
  // }

  return parts.join(' ');
}

//reset payment
void resetPaymentStatus(JobModelRepository jobRepo) {
  jobRepo.selectedUnpaid = true;
  jobRepo.selectedPaidCash = false;
  jobRepo.selectedPaidGCash = false;
  jobRepo.repoVarCashAmountVar.text = '';
  jobRepo.repoVarCashAmountVar.text = '';
}

// //only all edit should call this
// void syncRepoToSelectedALL(JobModelRepository jobRepo) {
//   //1 admin
//   jobRepo.currentEmpId = empIdGlobal;

//   //2 customer
//   jobRepo.selectedCustomerNameVar.text = jobRepo.customerName;

//   //3 queue status
//   if (jobRepo.riderPickup) {
//     jobRepo.repoVarSelectedIntRiderPickup = intRiderPickup;
//   }
//   if (jobRepo.forSorting) jobRepo.repoVarSelectedIntRiderPickup = intForSorting;

//   //4 package status
//   if (jobRepo.regular) jobRepo.selectedPackage = intRegularPackage;
//   if (jobRepo.sayosabon) jobRepo.selectedPackage = intSayoSabonPackage;
//   if (jobRepo.addOn) {
//     jobRepo.selectedPackage = intOthersPackage;
//     jobRepo.selectedPackagePrev = intOthersPackage;
//   }

//   //5 prices
//   if (jobRepo.addOn) {
//     jobRepo.repoVarTotalPriceOthers = jobRepo.finalPrice;
//     jobRepo.repoVarTotalPriceRegSS = 0;
//   } else {
//     jobRepo.repoVarTotalPriceRegSS = jobRepo.finalPrice;
//     jobRepo.repoVarTotalPriceOthers = 0;
//   }

//   //6 payment status
//   // jobRepo.selectedPaidGCashVerified = jobRepo.paidGCashVerified;

//   //6 payment status
//   jobRepo.repoVarCashAmountVar.text = jobRepo.paidCashAmount.toString();
//   jobRepo.repoVarGCashAmountVar.text = jobRepo.paidGCashAmount.toString();

//   //7 weight status
//   if (jobRepo.perKilo) jobRepo.selectedPerKilo = true;
//   if (jobRepo.perLoad) jobRepo.selectedPerKilo = false;

//   jobRepo.selectedFinalKilo = jobRepo.finalKilo;
//   jobRepo.selectedFinalLoad = jobRepo.finalLoad;

//   //8 list other items
//   jobRepo.selectedItems = List.from(jobRepo.items);
//   jobRepo.repoVarTotalPriceShortCutRegSS = jobRepo.items.fold(
//     0,
//     (sum, item) => sum + item.itemPrice,
//   );

//   //10 extras
//   if (jobRepo.selectedPackage != intOthersPackage) {
//     jobRepo.repoVarAddFabCount = jobRepo.items
//         .where((e) => e.itemUniqueId == addFabAnyItemModel.itemUniqueId)
//         .length;
//     jobRepo.repoVarAddExtraDryCount = jobRepo.items
//         .where((e) => e.itemUniqueId == xDItemModel.itemUniqueId)
//         .length;
//     jobRepo.repoVarAddExtraWashCount = jobRepo.items
//         .where((e) => e.itemUniqueId == xWashItemModel.itemUniqueId)
//         .length;
//     jobRepo.repoVarAddExtraSpinCount = jobRepo.items
//         .where((e) => e.itemUniqueId == xSpinItemModel.itemUniqueId)
//         .length;
//   } else {
//     jobRepo.repoVarAddFabCount = 0;
//     jobRepo.repoVarAddExtraDryCount = 0;
//     jobRepo.repoVarAddExtraWashCount = 0;
//     jobRepo.repoVarAddExtraSpinCount = 0;
//   }

//   //12 Remarks
//   jobRepo.selectedRemarksVar.text = jobRepo.remarks;
// }

// void syncRepoToSelectedSmall(JobModelRepository jobRepo) {
//   //2 customer
//   jobRepo.selectedCustomerNameVar.text = jobRepo.customerName;

//   //3 queue status
//   if (jobRepo.riderPickup) {
//     jobRepo.repoVarSelectedIntRiderPickup = intRiderPickup;
//   }
//   if (jobRepo.forSorting) jobRepo.repoVarSelectedIntRiderPickup = intForSorting;

//   //6 payment status
//   jobRepo.repoVarCashAmountVar.text = jobRepo.paidCashAmount.toString();
//   jobRepo.repoVarGCashAmountVar.text = jobRepo.paidGCashAmount.toString();

//   //8 list other items
//   jobRepo.selectedItems = List.from(jobRepo.items);
//   jobRepo.repoVarTotalPriceShortCutRegSS = jobRepo.items.fold(
//     0,
//     (sum, item) => sum + item.itemPrice,
//   );

//   jobRepo.selectedRemarksVar.text = jobRepo.remarks;
// }

//set selected to repository
//only all edit should call this
// void syncSelectedToRepositoryALL(JobModelRepository jobRepo) {
//   int computePromoCounter = 0;
//   int computeLoadForKg(double kg) {
//     double remainder = kg % 8;
//     int wholeEight = kg ~/ 8;
//     int lastCounter = 0;
//     if (remainder < 1) {
//       lastCounter = 0;
//     } else {
//       lastCounter = 1;
//     }
//     if (remainder >= 3) {
//       computePromoCounter = wholeEight + 1;
//     } else {
//       computePromoCounter = wholeEight;
//     }

//     return wholeEight + lastCounter;
//   }

//   //1 admin
//   //jobRepo.selectedCurrentEmpId = empIdGlobal;

//   //2 customer
//   //set by autocomplete

//   //3 queue status
//   jobRepo.forSorting = intForSorting == jobRepo.repoVarSelectedIntRiderPickup;
//   //only true if still false
//   //once true, should always true
//   if ((intRiderPickup == jobRepo.repoVarSelectedIntRiderPickup)) {
//     jobRepo.riderPickup =
//         intRiderPickup == jobRepo.repoVarSelectedIntRiderPickup;
//   }

//   //4 package status
//   jobRepo.regular = intRegularPackage == jobRepo.selectedPackage;
//   jobRepo.sayosabon = intSayoSabonPackage == jobRepo.selectedPackage;
//   jobRepo.addOn = intOthersPackage == jobRepo.selectedPackage;

//   //5 prices
//   if (jobRepo.selectedPackage == intOthersPackage) {
//     jobRepo.finalPrice = jobRepo.repoVarTotalPriceOthers;
//   } else {
//     jobRepo.finalPrice = jobRepo.repoVarTotalPriceRegSS;
//   }

//   //6 payment status
//   jobRepo.unpaid = true;
//   jobRepo.paidCashAmount = int.tryParse(jobRepo.repoVarCashAmountVar.text) ?? 0;
//   jobRepo.paidGCashAmount =
//       int.tryParse(jobRepo.repoVarGCashAmountVar.text) ?? 0;
//   //check if paidCash is enough vs bill
//   if (jobRepo.paidCash) {
//     //received by
//     jobRepo.paymentReceivedBy = empIdGlobal;
//     if (jobRepo.paidCashAmount >= jobRepo.finalPrice) {
//       //paid
//       jobRepo.unpaid = false;
//     }
//   }

//   //7 weight status
//   jobRepo.perKilo = false;
//   jobRepo.perLoad = false;
//   if (jobRepo.selectedPerKilo) {
//     jobRepo.perKilo = true;
//     jobRepo.finalKilo = jobRepo.selectedFinalKilo;
//     jobRepo.finalLoad = computeLoadForKg(jobRepo.selectedFinalKilo);
//     debugPrint('jobRepo.finalLoad=${jobRepo.finalLoad}');
//     jobRepo.promoCounter = computePromoCounter;
//     jobRepo.pricingSetup = showHowMany155or125Set(
//         computeTotalPrice(jobRepo.selectedFinalKilo, jobRepo), false, jobRepo);
//   } else {
//     jobRepo.perLoad = true;
//     jobRepo.finalLoad = jobRepo.selectedFinalLoad;
//     jobRepo.promoCounter = jobRepo.selectedFinalLoad;
//     jobRepo.pricingSetup = 'Load(s): ${jobRepo.selectedFinalLoad}';
//   }

//   //8 list other items
//   if (jobRepo.selectedItems.isNotEmpty) {
//     jobRepo.items = List.from(jobRepo.selectedItems);
//   }

//   //12
//   jobRepo.remarks = jobRepo.selectedRemarksVar.text;
// }

// void syncSelectedToRepositorySmall(JobModelRepository jobRepo) {
//   //3 queue status
//   jobRepo.forSorting = intForSorting == jobRepo.repoVarSelectedIntRiderPickup;
//   //only true if still false
//   //once true, should always true
//   if (jobRepo.riderPickup ||
//       intRiderPickup == jobRepo.repoVarSelectedIntRiderPickup) {
//     jobRepo.riderPickup =
//         intRiderPickup == jobRepo.repoVarSelectedIntRiderPickup;
//   }

//   //6 payment status
//   jobRepo.unpaid = true;
//   // jobRepo.paidCash;
//   // jobRepo.paidGCash;
//   jobRepo.paidCashAmount = int.tryParse(jobRepo.repoVarCashAmountVar.text) ?? 0;
//   jobRepo.paidGCashAmount =
//       int.tryParse(jobRepo.repoVarGCashAmountVar.text) ?? 0;
//   //check if paidCash is enough vs bill
//   if (jobRepo.paidCash) {
//     //received by
//     jobRepo.paymentReceivedBy = empIdGlobal;
//     if (jobRepo.paidCashAmount >= jobRepo.finalPrice) {
//       //paid
//       jobRepo.unpaid = false;
//     }
//   }
// }

Future<void> setSuppliesRepository(BuildContext context,
    {Timestamp? autoSalaryDate}) async {
  void resetAfterInsert() {
    SuppliesHistRepository.instance.reset();
    autocompleteSelected = CustomerModel(
        customerId: 0,
        name: '',
        address: '',
        contact: '',
        remarks: '',
        loyaltyCount: 0);
    customerAmountVar.text = "";
    remarksSuppliesVar.text = "";
    selectedFundCode = null;
  }

  SuppliesHistRepository.instance.setCustomerId(123); //dummy
  SuppliesHistRepository.instance.setLogDate(Timestamp.now());

  final sMH = SuppliesHistRepository.instance.suppliesModelHist!;

  await FsHandler.run(
    context: context,
    operation: () =>
        callDatabaseSuppliesCurrentAdd(sMH, autoSalaryDate: autoSalaryDate),
    successMessage: 'Saved successfully',
    onSuccess: resetAfterInsert,
  );
}

//laundry payment
Future<void> setRepositoryLaundryPayment(
    BuildContext context, String viaJobs, JobModelRepository jobRepo) async {
  //generate only when funds received ( paidCash, partialPaidCash )
  //only PaidCash or PartialPaidCash
  if (jobRepo.paidCash) {
    //auto generated for Laundry payment, once user tag job to paid.
    SuppliesHistRepository.instance.setItemName(getItemNameOnly(
        menuOthCashInOutFunds, menuOthLaundryPayment)); //cash laundry payment
    SuppliesHistRepository.instance.setItemId(menuOthCashInOutFunds);
    SuppliesHistRepository.instance
        .setItemUniqueId(menuOthLaundryPayment); //cash laundry payment
    SuppliesHistRepository.instance.setRemarks('auto via $viaJobs paid');

    await setSuppliesRepository(context);
  }
}

/// Records a cash payment delta to Supplies (SuppliesHist + SuppliesCurr).
/// [delta] = new paidCashAmount - previously recorded amount.
/// Only call when delta > 0 and paidCash is true.
Future<void> recordCashPaymentToSupplies(
  BuildContext context,
  JobModelRepository jobRepo,
  int delta,
) async {
  if (!jobRepo.paidCash || delta <= 0) return;
  SuppliesHistRepository.instance.setItemName(
      getItemNameOnly(menuOthCashInOutFunds, menuOthLaundryPayment));
  SuppliesHistRepository.instance.setItemId(menuOthCashInOutFunds);
  SuppliesHistRepository.instance.setItemUniqueId(menuOthLaundryPayment);
  SuppliesHistRepository.instance.setCurrentCounter(delta);
  SuppliesHistRepository.instance.setCustomerName(jobRepo.customerName);
  SuppliesHistRepository.instance.setCustomerId(jobRepo.customerId);
  SuppliesHistRepository.instance
      .setRemarks('auto via paid ${jobRepo.remarks}');
  await setSuppliesRepository(context);
}

//revert laundry payment
Future<void> revertLaundryPaymentSuppliesHistory(
    BuildContext context, String viaJobs, JobModelRepository jobRepo) async {
  //generate only when funds received and needs to revert ( paidCash, partialPaidCash )
  //only PaidCash or PartialPaidCash
  if (jobRepo.paidCash) {
    //auto generated for Laundry payment, once user tag job to paid, reverted as funds out
    SuppliesHistRepository.instance.setItemName(getItemNameOnly(
        menuOthCashInOutFunds, menuOthUniqIdFundsOut)); //funds out
    SuppliesHistRepository.instance.setItemId(menuOthCashInOutFunds);
    SuppliesHistRepository.instance
        .setItemUniqueId(menuOthUniqIdFundsOut); //funds out
    SuppliesHistRepository.instance.setRemarks('auto via $viaJobs unpaid');

    // if (jobRepo.partialPaidCashAmount > 0) {
    //   SuppliesHistRepository.instance
    //       .setCurrentCounter(jobRepo.partialPaidCashAmount);
    // } else {
    //   SuppliesHistRepository.instance.setCurrentCounter(jobRepo.finalPrice);
    // }

    await setSuppliesRepository(context);
  }
}

/// STEP 1: Create SuppliesModelHist object with all proper fields
SuppliesModelHist _createSuppliesModel(
  JobModelRepository jobRepo,
  int delta,
  String suppliersRemarks,
) {
  return SuppliesModelHist(
    docId: '',
    countId: 0,
    itemId: menuOthCashInOutFunds,
    itemUniqueId: menuOthLaundryPayment,
    itemName: 'Laundry Payment #${jobRepo.jobId}',
    currentCounter: delta,
    currentStocks: 0,
    logDate: Timestamp.now(),
    empId: empIdGlobal,
    customerId: jobRepo.customerId,
    customerName: jobRepo.customerName,
    remarks: 'auto via paid $suppliersRemarks',
    expenseAmount: 0,
    backend_tag: 'Y',
  );
}

/// STEP 2: Record audit to SuppliesHist_Audit atomically in job database
/// Returns auditDocId for later backend_tag update
Future<String> _recordAuditToJobDatabase(
  SuppliesModelHist sMH,
  JobModelRepository jobRepo,
  FirebaseFirestore jobDatabase,
  String jobCollectionRef,
) async {
  String auditDocId = '';

  debugPrint('Recording to SuppliesHist_Audit in job database');
  await jobDatabase.runTransaction((tx) async {
    auditDocId =
        'audit_${jobRepo.docId}_${DateTime.now().millisecondsSinceEpoch}';
    final auditRef = jobDatabase.collection(jobCollectionRef).doc(auditDocId);

    sMH.docId = auditDocId;
    debugPrint('Setting SuppliesHist_Audit document: ${auditRef.path}');
    debugPrint('Document data: ${sMH.toJson()}');
    tx.set(auditRef, sMH.toJson());
    debugPrint('SuppliesHist_Audit tx.set() called with backend_tag=Y');
  }).catchError((error) {
    debugPrint('Transaction error: $error');
    throw error;
  });

  return auditDocId;
}

/// STEP 3: Record supplies to central Supplies DB (SuppliesHist + SuppliesCurr)
Future<void> _recordSuppliesToCentralDB(SuppliesModelHist sMH) async {
  debugPrint('Recording to central Supplies DB (SuppliesHist + SuppliesCurr)');
  await callDatabaseSuppliesCurrentAdd(sMH);
}

/// STEP 4: Update audit backend_tag to 'N' after supplies insert succeeds
Future<void> _updateAuditBackendTag(
  String auditDocId,
  FirebaseFirestore jobDatabase,
  String jobCollectionRef,
) async {
  if (auditDocId.isEmpty) return;

  try {
    await jobDatabase
        .collection(jobCollectionRef)
        .doc(auditDocId)
        .update({'BackendTag': 'N'});
    debugPrint(
        '✅ Audit backend_tag updated to N after supplies insert: $auditDocId');
  } catch (e) {
    debugPrint('⚠️ WARNING: Failed to update audit backend_tag: $e');
  }
}

/// Main caller: Orchestrates all steps for recording cash payment to supplies and audit
/// Step 1: Create SuppliesModelHist
/// Step 2: Record to SuppliesHist_Audit (if jobDatabase provided) - ALWAYS recorded
/// Step 3: Record to central Supplies DB (SuppliesHist + SuppliesCurr) - skipped if skipSupplies=true
/// Step 4: Update audit backend_tag
///
/// [skipSupplies] - If true, skips ONLY Step 3 (supplies recording) but audit is still recorded
Future<void> recordCashPaymentSuppliesOnly(
  BuildContext context,
  JobModelRepository jobRepo,
  int delta, [
  String? cleanRemarks,
  FirebaseFirestore? jobDatabase,
  String? jobCollectionRef,
  bool skipSupplies = false,
]) async {
  if (!jobRepo.paidCash || delta <= 0) return;

  try {
    // Use cleanRemarks if provided, otherwise use jobRepo.remarks
    final suppliersRemarks = cleanRemarks ?? jobRepo.remarks;

    // ========== STEP 1: Create SuppliesModelHist ==========
    final sMH = _createSuppliesModel(jobRepo, delta, suppliersRemarks);
    String auditDocId = '';

    // ========== STEP 2: Record audit to job database ==========
    // ALWAYS recorded, regardless of skipSupplies flag
    if (jobDatabase != null && jobCollectionRef != null) {
      auditDocId = await _recordAuditToJobDatabase(
        sMH,
        jobRepo,
        jobDatabase,
        jobCollectionRef,
      );
    }

    // ========== STEP 3: Record supplies to central DB ==========
    // SKIPPED if skipSupplies=true, but audit (Step 2) is still recorded
    if (!skipSupplies) {
      await _recordSuppliesToCentralDB(sMH);
    } else {
      debugPrint('⏭️ SKIPPING Step 3: Supplies recording (skipSupplies=true)');
      debugPrint('✅ But audit was recorded in Step 2');
    }

    // ========== STEP 4: Update audit backend_tag ==========
    if (jobDatabase != null && jobCollectionRef != null) {
      await _updateAuditBackendTag(auditDocId, jobDatabase, jobCollectionRef);
    }

    // Success - show snackbar
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Supplies recorded successfully'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
        ),
      );
    }

    debugPrint('recordCashPaymentSuppliesOnly completed successfully');
  } catch (e) {
    debugPrint('Supplies recording failed: $e');

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to record supplies: $e',
          ),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    }
    rethrow;
  }
}

/// Record cash payment to supplies history and current
/// Record cash payment to supplies after checking markers
Future<void> recordCashPaymentAtomicTransaction(
  BuildContext context,
  JobModelRepository jobRepo,
  int delta, [
  String? cleanRemarks,
]) async {
  if (!jobRepo.paidCash || delta <= 0) return;

  // Set flag to indicate this function was called
  jobRepo.requestForAdmin = true;
  debugPrint(
      'recordCashPaymentAtomicTransaction called - set requestForAdmin = true');

  try {
    // Use cleanRemarks if provided, otherwise use jobRepo.remarks
    final suppliersRemarks = cleanRemarks ?? jobRepo.remarks;

    // Create the SuppliesModelHist with all proper fields
    final sMH = SuppliesModelHist(
      docId: '',
      countId: 0,
      itemId: menuOthCashInOutFunds,
      itemUniqueId: menuOthLaundryPayment,
      itemName: getItemNameOnly(menuOthCashInOutFunds, menuOthLaundryPayment),
      currentCounter: delta,
      currentStocks: 0,
      logDate: Timestamp.now(),
      empId: empIdGlobal,
      customerId: jobRepo.customerId,
      customerName: jobRepo.customerName,
      remarks: 'auto via paid $suppliersRemarks',
      expenseAmount: 0,
    );

    // Call directly without going through setSuppliesRepository which overwrites fields
    await callDatabaseSuppliesCurrentAdd(sMH);

    // Success - show snackbar
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Supplies recorded successfully'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
        ),
      );
    }

    // Clear flag on successful completion
    jobRepo.requestForAdmin = false;
    debugPrint(
        'recordCashPaymentAtomicTransaction completed successfully - set requestForAdmin = false');
  } catch (e) {
    debugPrint('Supplies recording failed: $e');

    // Mark in remarks that it failed
    final failureMarker = '[Failed to insert record]';
    if (!jobRepo.selectedRemarksVar.text.contains(failureMarker)) {
      jobRepo.selectedRemarksVar.text =
          '${jobRepo.selectedRemarksVar.text} $failureMarker'.trim();
      jobRepo.remarks = jobRepo.selectedRemarksVar.text;
    }

    // Flag remains true when there's an error (indicating incomplete operation)
    debugPrint(
        'recordCashPaymentAtomicTransaction failed - requestForAdmin remains true');

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to record supplies: $e',
          ),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }
}

/// Record GCash payment to supplies after checking markers
/// Also records to SuppliesHist_Audit in the same database as GCash (atomic transaction)
Future<void> recordGCashPaymentAtomicTransaction(
  BuildContext context,
  GCashModel gCashModel,
  String itemName,
  int customerAmount,
  String customerName,
  String remarks, [
  String? cleanRemarks,
]) async {
  try {
    debugPrint('=== START recordGCashPaymentAtomicTransaction ===');
    debugPrint('GCash DocId: ${gCashModel.docId}');
    debugPrint('Amount: $customerAmount');
    debugPrint('Customer: $customerName');

    // Use cleanRemarks if provided, otherwise use remarks
    final suppliersRemarks = cleanRemarks ?? remarks;

    // Create the SuppliesModelHist with all proper fields
    final sMH = SuppliesModelHist(
      docId: '',
      countId: 0,
      itemId: menuOthCashInOutFunds,
      itemUniqueId: gCashModel.itemUniqueId,
      itemName: itemName,
      currentCounter: customerAmount,
      currentStocks: 0,
      logDate: Timestamp.now(),
      empId: empIdGlobal,
      customerId: 0,
      customerName: customerName,
      remarks: 'GCash $itemName $suppliersRemarks',
      expenseAmount: 0,
    );

    debugPrint('SuppliesModelHist created: ${sMH.toJson()}');

    // Record to SuppliesHist_Audit in GCash database
    final gcashFirestore = FirebaseService.gcashPendingDoneFirestore;
    debugPrint(
        '📍 STEP 1: Getting GCash Firestore instance - Project: gcashpendingdoneonly');

    final docId =
        'audit_${gCashModel.docId}_${DateTime.now().millisecondsSinceEpoch}';
    debugPrint('📍 STEP 3: Generated docId: $docId');

    final auditRef = gcashFirestore.collection('SuppliesHist_Audit').doc(docId);
    debugPrint('📍 STEP 5: Document reference path: ${auditRef.path}');

    // Update sMH with the actual docId that will be used in Firestore
    sMH.docId = docId;
    debugPrint('📍 STEP 6: Updated SuppliesModelHist.docId to: $docId');

    try {
      debugPrint(
          '🟡 INSERTING TO AUDIT: About to insert SuppliesHist_Audit in GCash DB');
      await auditRef.set(sMH.toJson()).timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          debugPrint('❌ TIMEOUT: Write to SuppliesHist_Audit took too long');
          throw TimeoutException('Write timeout');
        },
      );
      debugPrint('✅ AUDIT INSERTED: SuppliesHist_Audit created successfully');
    } on FirebaseException catch (fbe) {
      debugPrint('❌ FIREBASE ERROR writing to SuppliesHist_Audit');
      debugPrint('   Code: ${fbe.code}');
      debugPrint('   Message: ${fbe.message}');
      debugPrint('   Plugin: ${fbe.plugin}');
      // Log but continue - don't block Supplies DB write
    } catch (e) {
      debugPrint('❌ GENERIC ERROR writing to SuppliesHist_Audit');
      debugPrint('   Type: ${e.runtimeType}');
      debugPrint('   Message: $e');
      // Log but continue - don't block Supplies DB write
    }

    // Call directly without going through setSuppliesRepository which overwrites fields
    // This writes to the central Supplies DB (separate, not atomic)
    debugPrint(
        '🟡 INSERTING TO SUPPLIES: About to insert SuppliesHist in Supplies DB');
    try {
      await callDatabaseSuppliesCurrentAdd(sMH);
      debugPrint('✅ SUPPLIES INSERTED: SuppliesHist created successfully');
    } catch (suppliesError) {
      debugPrint('❌ Supplies DB write FAILED: $suppliesError');
      rethrow;
    }

    // Success - show snackbar
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('GCash supplies recorded successfully'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
        ),
      );
    }

    debugPrint('=== END recordGCashPaymentAtomicTransaction SUCCESS ===');
  } catch (e) {
    debugPrint('=== END recordGCashPaymentAtomicTransaction ERROR ===');
    debugPrint('GCash supplies recording failed: $e');

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to record GCash supplies: $e',
          ),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }
}

Future<Uint8List?> pickImageUniversal() async {
  if (kIsWeb) {
    // Show dialog to choose between camera and gallery on web
    final source = await showDialog<String>(
      context: navigatorKey.currentContext!,
      builder: (context) => AlertDialog(
        title: const Text('Select Image Source'),
        content: const Text('Choose how to get the image:'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'camera'),
            child: const Text('📷 Camera'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'gallery'),
            child: const Text('🖼️ Gallery'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (source == null) return null;

    final uploadInput = html.FileUploadInputElement();
    uploadInput.accept = 'image/*';

    // For camera on mobile browsers, use capture attribute
    if (source == 'camera') {
      uploadInput.setAttribute('capture', 'environment');
    }

    uploadInput.click();

    await uploadInput.onChange.first;

    final file = uploadInput.files?.first;
    if (file == null) return null;

    final reader = html.FileReader();
    reader.readAsArrayBuffer(file);
    await reader.onLoad.first;

    return reader.result as Uint8List;
  } else {
    final ImagePicker picker = ImagePicker();

    // Show dialog to choose between camera and gallery
    final source = await showDialog<ImageSource>(
      context: navigatorKey.currentContext!,
      builder: (context) => AlertDialog(
        title: const Text('Select Image Source'),
        content: const Text('Choose how to get the image:'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ImageSource.camera),
            child: const Text('📷 Camera'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, ImageSource.gallery),
            child: const Text('🖼️ Gallery'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (source == null) return null;

    final XFile? picked = await picker.pickImage(source: source);

    if (picked == null) return null;

    return await picked.readAsBytes();
  }
}

Future<Uint8List> compressImage(Uint8List bytes) async {
  final compressed = await FlutterImageCompress.compressWithList(
    bytes,
    minWidth: 900, // resize width
    quality: 65, // 0–100 (65 is good balance)
    format: CompressFormat.jpeg,
  );

  return compressed;
}

void addOtherItem(JobModelRepository jobRepo, OtherItemModel item,
    {BuildContext? context}) {
  // Check if item is from the restricted group
  const restrictedGroup = [
    418,
    419,
    425,
    427
  ]; // menuOthW8t9, menuOthW9t10, menuOth150, menuOth225

  if (restrictedGroup.contains(item.itemId)) {
    // Check if any item from the restricted group already exists
    final hasRestrictedItem = jobRepo.selectedItems
        .any((existingItem) => restrictedGroup.contains(existingItem.itemId));

    if (hasRestrictedItem) {
      // Show snackbar if context is provided
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Only 1 type of extended kilo is allowed.'),
            duration: Duration(milliseconds: 1500),
          ),
        );
      }
      // Don't add - already has one from this group
      return;
    }
  }

  jobRepo.selectedItems.add(item);
  jobRepo.repoVarTotalPriceOthers += item.itemPrice;
}

/// Add a bundle of items (e.g., 155 + 418 for menuOthW8t9)
/// Returns true if added successfully, false if prevented
bool addOtherItemBundle(JobModelRepository jobRepo, List<OtherItemModel> items,
    {BuildContext? context}) {
  // Check if any item in the bundle is from the restricted group
  const restrictedGroup = [
    418,
    419,
    425,
    427
  ]; // menuOthW8t9, menuOthW9t10, menuOth150, menuOth225

  final hasRestrictedInBundle =
      items.any((item) => restrictedGroup.contains(item.itemId));

  if (hasRestrictedInBundle) {
    // Check if any item from the restricted group already exists in selectedItems
    final hasRestrictedItem = jobRepo.selectedItems
        .any((existingItem) => restrictedGroup.contains(existingItem.itemId));

    if (hasRestrictedItem) {
      // Show snackbar if context is provided
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Only 1 type of extended kilo is allowed.'),
            duration: Duration(milliseconds: 1500),
          ),
        );
      }
      // Don't add any items from this bundle
      return false;
    }
  }

  // Add all items in the bundle
  for (var item in items) {
    jobRepo.selectedItems.add(item);
    jobRepo.repoVarTotalPriceOthers += item.itemPrice;
  }
  return true;
}

void removeOtherItem(JobModelRepository jobRepo, OtherItemModel item) {
  jobRepo.selectedItems.remove(item);
  jobRepo.repoVarTotalPriceOthers -= item.itemPrice;
}

/// Compute bonus based on eligible item loads for the given employee and coverage date
/// Queries both Jobs_done and Jobs_completed tables
/// Uses Q15_FinalLoadForBonus if available (already calculated from eligible items)
/// Falls back to calculating from eligible items only if Q15_FinalLoadForBonus is 0
/// Eligible items: menuOth155, menuOth195, menuOth165, menuOth125, menuOth225, menuOth150, menuOthW9t10
/// Records multiple bonus tiers: 50php per 10 loads starting at 20
/// Each tier is recorded directly to EmployeeHist/Curr (NOT to SuppliesHist/Curr)
Future<void> computeBonus(
    String empId, String coverageDate, DateTime coverageDateTime) async {
  try {
    // Add 1 second delay to ensure timestamp is different from job creation
    await Future.delayed(const Duration(seconds: 1));

    // Skip bonus for Lorie, Ket, DonF
    const staffNoBonus = {'#1919', '1313#', '1616#'};

    if (staffNoBonus.contains(empId)) {
      debugPrint('Employee $empId is excluded from bonus - skipping');
      return;
    }

    // Query both Jobs_done and Jobs_completed databases for jobs on the coverage date
    final jobsDoneDb = FirebaseService.jobsDoneFirestore;
    final primaryDb = FirebaseFirestore.instance;

    // Parse coverage date from format YYYYMMDD
    final year = int.parse(coverageDate.substring(0, 4));
    final month = int.parse(coverageDate.substring(4, 6));
    final day = int.parse(coverageDate.substring(6, 8));

    final coverageDateStart = DateTime(year, month, day);
    final coverageDateEnd = DateTime(year, month, day, 23, 59, 59);

    final timestampStart = Timestamp.fromDate(coverageDateStart);
    final timestampEnd = Timestamp.fromDate(coverageDateEnd);

    // Query Jobs_done collection for jobs on coverage date
    final jobsDoneSnapshot = await jobsDoneDb
        .collection(JOBS_DONE_REF)
        .where('A05_DateD', isGreaterThanOrEqualTo: timestampStart)
        .where('A05_DateD', isLessThanOrEqualTo: timestampEnd)
        .get();

    // Query Jobs_completed collection for jobs on coverage date
    final jobsCompletedSnapshot = await primaryDb
        .collection(JOBS_COMPLETED_REF)
        .where('A05_DateD', isGreaterThanOrEqualTo: timestampStart)
        .where('A05_DateD', isLessThanOrEqualTo: timestampEnd)
        .get();

    // Eligible item IDs for bonus calculation
    const Set<int> eligibleItemIds = {
      menuOth155,
      menuOth195,
      menuOth165,
      menuOth125,
      menuOth225,
      menuOth150,
      menuOthW9t10
    };

    // Sum up Q15_FinalLoadForBonus from both collections
    int totalLoadForBonus = 0;

    // Sum from Jobs_done
    for (var doc in jobsDoneSnapshot.docs) {
      final data = doc.data();
      final finalLoadForBonus = data['Q15_FinalLoadForBonus'] as int? ?? 0;
      totalLoadForBonus += finalLoadForBonus;
    }

    // Sum from Jobs_completed
    for (var doc in jobsCompletedSnapshot.docs) {
      final data = doc.data();
      final finalLoadForBonus = data['Q15_FinalLoadForBonus'] as int? ?? 0;
      totalLoadForBonus += finalLoadForBonus;
    }

    // Calculate sumFinalLoad: sum of finalLoad filtered by eligible items only
    int sumFinalLoad = 0;

    // Sum finalLoad from eligible items in Jobs_done
    for (var doc in jobsDoneSnapshot.docs) {
      final data = doc.data();
      final items = (data['items'] as List<dynamic>?) ?? [];

      int jobEligibleLoad = 0;
      for (var itemData in items) {
        final itemId = itemData['ItemId'] as int?;
        if (itemId != null && eligibleItemIds.contains(itemId)) {
          // Count each eligible item as 1 or 2 loads
          if ([menuOth195, menuOth165].contains(itemId)) {
            jobEligibleLoad += 2;
          } else {
            jobEligibleLoad += 1;
          }
        }
      }

      sumFinalLoad += jobEligibleLoad;
    }

    // Sum finalLoad from eligible items in Jobs_completed
    for (var doc in jobsCompletedSnapshot.docs) {
      final data = doc.data();
      final items = (data['items'] as List<dynamic>?) ?? [];

      int jobEligibleLoad = 0;
      for (var itemData in items) {
        final itemId = itemData['ItemId'] as int?;
        if (itemId != null && eligibleItemIds.contains(itemId)) {
          // Count each eligible item as 1 or 2 loads
          if ([menuOth195, menuOth165].contains(itemId)) {
            jobEligibleLoad += 2;
          } else {
            jobEligibleLoad += 1;
          }
        }
      }

      sumFinalLoad += jobEligibleLoad;
    }

    // Determine finalLoadReference: use totalLoadForBonus if available, else use sumFinalLoad
    int finalLoadReference =
        totalLoadForBonus > 0 ? totalLoadForBonus : sumFinalLoad;

    // Record bonus: CUMULATIVE based on load brackets
    // 21-25 = +25, 26-30 = +25, 31-40 = +50, 41-50 = +50, 51-60 = +50, etc.
    // Multiple entries are recorded (one per bracket reached)
    // Example: 27 loads = 2 entries (₱25 + ₱25 = ₱50 total)
    if (finalLoadReference > 20) {
      // Get employee name from mapEmpId
      final empName = mapEmpId[empId] ?? empId;

      // Define brackets: [min, max, bonus amount]
      final List<Map<String, int>> brackets = [];

      // Add brackets based on load count
      if (finalLoadReference >= 21)
        brackets.add({'min': 21, 'max': 25, 'amount': 25});
      if (finalLoadReference >= 26)
        brackets.add({'min': 26, 'max': 30, 'amount': 25});
      if (finalLoadReference >= 31)
        brackets.add({'min': 31, 'max': 40, 'amount': 50});
      if (finalLoadReference >= 41)
        brackets.add({'min': 41, 'max': 50, 'amount': 50});

      // For 51+, add additional ₱50 brackets for each 10 loads
      if (finalLoadReference >= 51) {
        int currentBracketStart = 51;
        while (currentBracketStart <= finalLoadReference) {
          brackets.add({
            'min': currentBracketStart,
            'max': currentBracketStart + 9,
            'amount': 50
          });
          currentBracketStart += 10;
        }
      }

      // Record ONE bonus entry for each bracket crossed
      for (final bracket in brackets) {
        final bonusAmount = bracket['amount']!;

        final employeeModel = EmployeeModel(
          empId: empId,
          docId: "",
          countId: 0,
          currentCounter: bonusAmount,
          currentStocks: 0,
          itemId: menuOthCashInOutFunds,
          itemUniqueId:
              menuOthSalaryPayment, // Using salary payment code for bonus
          itemName: 'Bonus Payment',
          logDate: Timestamp.now(),
          logBy: empIdGlobal,
          empName: empName,
          remarks:
              'Auto generated $coverageDate $finalLoadReference Loads +P$bonusAmount.00',
          autoSalaryDate: Timestamp.fromDate(coverageDateTime),
        );

        // Insert directly to EmployeeCurrent (which also creates EmployeeHist entry)
        final databaseEmployeeCurrent = DatabaseEmployeeCurrent();
        await databaseEmployeeCurrent.addEmployeeCurr(employeeModel);
      }
    }
  } catch (e) {
    debugPrint('Error computing bonus: $e');
  }
}

/// Build item remarks summary from job items (Det and Fab items)
/// Returns a string like "2-Ariel 1-Fab-WKL(any SOF)" with qty-itemName format
String buildItemRemarksFromJob(List<OtherItemModel> items) {
  if (items.isEmpty) {
    return '';
  }

  // Count items by group and name
  Map<String, int> detCounts = {};
  Map<String, int> fabCounts = {};

  for (var item in items) {
    if (item.itemGroup == 'Det') {
      detCounts[item.itemName] = (detCounts[item.itemName] ?? 0) + 1;
    } else if (item.itemGroup == 'Fab') {
      fabCounts[item.itemName] = (fabCounts[item.itemName] ?? 0) + 1;
    }
  }

  List<String> result = [];

  // Add Det items
  detCounts.forEach((name, qty) {
    result.add('$qty-$name');
  });

  // Add Fab items
  fabCounts.forEach((name, qty) {
    result.add('$qty-$name');
  });

  return result.join(' ');
}
