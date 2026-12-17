import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:laundry_firebase/core/global/variables.dart';
import 'package:laundry_firebase/core/services/firebase_service.dart';
import 'package:laundry_firebase/features/employees/models/employeemodel.dart';

class ThirteenthMonthReviewPage extends StatefulWidget {
  const ThirteenthMonthReviewPage({super.key});

  @override
  State<ThirteenthMonthReviewPage> createState() =>
      _ThirteenthMonthReviewPageState();
}

class _ThirteenthMonthReviewPageState extends State<ThirteenthMonthReviewPage> {
  late TextEditingController _yearController;
  String? _selectedStaffId;
  String? _selectedStaffName;
  List<MapEntry<String, String>> _staffList = [];

  int _totalRecords = 0;
  List<EmployeeModel> _reviewData = [];
  bool _isLoading = false;
  bool _isExporting = false;

  final _moneyFormatter = NumberFormat("#,##0.00");

  @override
  void initState() {
    super.initState();
    _yearController =
        TextEditingController(text: DateTime.now().year.toString());
    _loadStaffList();
  }

  Future<void> _loadStaffList() async {
    try {
      setState(() {
        _staffList = mapEmpId.entries.toList();
        _staffList = _staffList
            .where((e) => e.key != '1313#' && e.key != '1616#')
            .toList();
      });
    } catch (e) {
      _showErrorDialog('Failed to load staff list: $e');
    }
  }

  Future<void> _queryRecords() async {
    if (_yearController.text.isEmpty) {
      _showErrorDialog('Please enter a year');
      return;
    }

    setState(() => _isLoading = true);

    try {
      int year = int.parse(_yearController.text);
      final startDate = DateTime(year, 1, 1);
      final endDate = DateTime(year, 12, 31, 23, 59, 59);

      final snapshot = await FirebaseService.employeeFirestore
          .collection('EmployeeHist')
          .where('LogDate',
              isGreaterThanOrEqualTo: Timestamp.fromDate(startDate))
          .where('LogDate', isLessThanOrEqualTo: Timestamp.fromDate(endDate))
          .get();

      setState(() {
        _totalRecords = snapshot.docs.length;
        _isLoading = false;
      });

      debugPrint('Query complete: $_totalRecords records for year $year');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Total records for $year: $_totalRecords')),
      );
    } catch (e) {
      debugPrint('Error querying records: $e');
      _showErrorDialog('Error querying records: $e');
      setState(() => _isLoading = false);
    }
  }

  Future<void> _exportRecords() async {
    if (_yearController.text.isEmpty) {
      _showErrorDialog('Please enter a year');
      return;
    }

    final year = _yearController.text;
    final collectionName = 'EmployeeHist_$year';

    setState(() => _isExporting = true);

    try {
      // Show loading dialog
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: Center(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('Exporting records...'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      // Delete existing collection (all documents)
      final existingSnap = await FirebaseService.employeeFirestore
          .collection(collectionName)
          .get();
      for (final doc in existingSnap.docs) {
        await doc.reference.delete();
      }

      // Query EmployeeHist records for the selected year only
      int yearInt = int.parse(year);
      final startDate = DateTime(yearInt, 1, 1);
      final endDate = DateTime(yearInt, 12, 31, 23, 59, 59);

      final snapshot = await FirebaseService.employeeFirestore
          .collection('EmployeeHist')
          .where('LogDate',
              isGreaterThanOrEqualTo: Timestamp.fromDate(startDate))
          .where('LogDate', isLessThanOrEqualTo: Timestamp.fromDate(endDate))
          .get();

      // Insert into new collection
      final batch = FirebaseService.employeeFirestore.batch();
      for (final doc in snapshot.docs) {
        final data = doc.data();
        batch.set(
          FirebaseService.employeeFirestore
              .collection(collectionName)
              .doc(doc.id),
          data,
        );
      }
      await batch.commit();

      Navigator.pop(context); // Close loading dialog

      setState(() => _isExporting = false);

      debugPrint(
          'Export complete: ${snapshot.docs.length} records exported to $collectionName');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Successfully exported ${snapshot.docs.length} records to $collectionName'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      Navigator.pop(context); // Close loading dialog
      debugPrint('Error exporting records: $e');
      _showErrorDialog('Error exporting records: $e');
      setState(() => _isExporting = false);
    }
  }

  Future<void> _reviewRecords() async {
    if (_selectedStaffId == null || _selectedStaffId!.isEmpty) {
      _showErrorDialog('Please select a staff member');
      return;
    }

    if (_yearController.text.isEmpty) {
      _showErrorDialog('Please enter a year');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final year = _yearController.text;
      final collectionName = 'EmployeeHist_$year';

      final snapshot = await FirebaseService.employeeFirestore
          .collection(collectionName)
          .where('EmpId', isEqualTo: _selectedStaffId)
          .orderBy('LogDate', descending: true)
          .get();

      setState(() {
        _reviewData = snapshot.docs.map((doc) {
          final model = EmployeeModel.fromJson(doc.data());
          // Set the actual Firestore document ID
          model.docId = doc.id;
          return model;
        }).toList();
        _isLoading = false;
      });
    } catch (e) {
      // Print full error to browser console
      debugPrint(
          '════════════════════════════════════════════════════════════');
      debugPrint('FIRESTORE ERROR - 13th Month Review');
      debugPrint(
          '════════════════════════════════════════════════════════════');
      debugPrint('Error retrieving review data: $e');
      debugPrint(
          '════════════════════════════════════════════════════════════');

      if (mounted) {
        _showErrorDialog('Error retrieving review data: $e');
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _deleteRecord(EmployeeModel record) async {
    if (!mounted) return;

    final year = _yearController.text;
    final collectionName = 'EmployeeHist_$year';

    try {
      // Delete from Firestore in background
      await FirebaseService.employeeFirestore
          .collection(collectionName)
          .doc(record.docId)
          .delete();

      // Remove from displayed list in UI
      if (mounted) {
        setState(() {
          final beforeCount = _reviewData.length;
          _reviewData.removeWhere((r) => r.docId == record.docId);
          final afterCount = _reviewData.length;
          debugPrint('=== DELETE RESULT ===');
          debugPrint('Before: $beforeCount records');
          debugPrint('After: $afterCount records');
          debugPrint('Deleted DocID: ${record.docId}');
          debugPrint(
              'Remaining DocIDs: ${_reviewData.map((r) => r.docId).toList()}');
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Record deleted: ${record.itemName}'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _showErrorDialog('Error deleting record: $e');
      }
    }
  }

  Future<void> _updateRecord(
      EmployeeModel record, String field, dynamic value) async {
    final year = _yearController.text;
    final collectionName = 'EmployeeHist_$year';

    try {
      await FirebaseService.employeeFirestore
          .collection(collectionName)
          .doc(record.docId)
          .update({field: value});

      // Refresh the data
      await _reviewRecords();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Record updated successfully')),
      );
    } catch (e) {
      _showErrorDialog('Error updating record: $e');
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Error'),
        content: Text(message),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showEditDialog(
      EmployeeModel record, String field, String label, dynamic currentValue) {
    final controller = TextEditingController(text: currentValue.toString());

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Edit $label'),
        content: TextField(
          controller: controller,
          keyboardType: field == 'CurrentCounter' || field == 'CurrentStocks'
              ? TextInputType.number
              : TextInputType.text,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final newValue = controller.text;
              Navigator.pop(context);

              // Convert to appropriate type
              dynamic convertedValue = newValue;
              if (field == 'CurrentCounter' || field == 'CurrentStocks') {
                convertedValue = int.tryParse(newValue) ?? currentValue;
              }

              _updateRecord(record, field, convertedValue);
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _yearController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('13th Month Review'),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // INPUT SECTION
            Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Input Section',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 16),
                    // Year Input
                    TextField(
                      controller: _yearController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Year',
                        hintText: 'Enter year (e.g., 2026)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        prefixIcon: const Icon(Icons.calendar_today),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Query and Export Buttons
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isLoading ? null : _queryRecords,
                            icon: const Icon(Icons.search),
                            label: const Text('Query'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue,
                              disabledBackgroundColor: Colors.grey,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _isExporting ? null : _exportRecords,
                            icon: _isExporting
                                ? SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        Theme.of(context).primaryColor,
                                      ),
                                    ),
                                  )
                                : const Icon(Icons.download),
                            label:
                                Text(_isExporting ? 'Exporting...' : 'Export'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green,
                              disabledBackgroundColor: Colors.grey,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_totalRecords > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          'Total records for ${_yearController.text}: $_totalRecords',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.green,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // STAFF SELECTION
            Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'List All Staff',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      value: _selectedStaffId,
                      onChanged: (value) {
                        setState(() {
                          _selectedStaffId = value;
                          _selectedStaffName = _staffList
                              .firstWhere((s) => s.key == value,
                                  orElse: () => MapEntry('', ''))
                              .value;
                          _reviewData = [];
                        });
                      },
                      decoration: InputDecoration(
                        labelText: 'Staff Member *',
                        hintText: 'Select a staff member',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        prefixIcon: const Icon(Icons.person),
                      ),
                      items: _staffList
                          .map<DropdownMenuItem<String>>(
                              (staff) => DropdownMenuItem<String>(
                                    value: staff.key,
                                    child: Text(staff.value),
                                  ))
                          .toList(),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isLoading ? null : _reviewRecords,
                        icon: _isLoading
                            ? SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Theme.of(context).primaryColor,
                                  ),
                                ),
                              )
                            : const Icon(Icons.visibility),
                        label: Text(
                          _isLoading ? 'Loading...' : 'Review',
                          style: const TextStyle(fontSize: 16),
                        ),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          backgroundColor: Colors.deepPurple,
                          disabledBackgroundColor: Colors.grey,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // REVIEW DATA - EMPLOYEE HIST FORMAT
            if (_reviewData.isNotEmpty)
              Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '📊 REVIEW RECORDS - $_selectedStaffName',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 300,
                        child: ListView.builder(
                          itemCount: _reviewData.length,
                          itemBuilder: (context, index) {
                            final record = _reviewData[index];
                            final date = record.logDate.toDate();
                            final formattedDate =
                                DateFormat('MM/dd hh:mm a').format(date);
                            final bNegative = record.currentCounter < 0;
                            final bNegativePCF = record.currentStocks < 0;

                            // Alternate row colors (zig-zag)
                            final isEvenRow = index % 2 == 0;
                            final rowColor =
                                isEvenRow ? Colors.grey[200] : Colors.grey[100];

                            return Container(
                              height: 24,
                              margin: const EdgeInsets.only(bottom: 2),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: rowColor,
                                border: const Border(
                                  bottom: BorderSide(
                                    color: Color.fromARGB(255, 89, 89, 89),
                                    width: 0.6,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  // Delete button
                                  IconButton(
                                    icon: const Icon(Icons.delete,
                                        color: Colors.red, size: 16),
                                    padding: const EdgeInsets.all(2),
                                    constraints: const BoxConstraints(
                                        minWidth: 24, minHeight: 24),
                                    onPressed: () {
                                      showDialog(
                                        context: context,
                                        builder: (context) => AlertDialog(
                                          title: const Text('Delete Record'),
                                          content: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                  'Are you sure you want to delete this record?'),
                                              const SizedBox(height: 12),
                                              Text(
                                                'Record to be deleted:',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelSmall,
                                              ),
                                              const SizedBox(height: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.all(8),
                                                decoration: BoxDecoration(
                                                  color: Colors.grey[200],
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'Date: ${DateFormat('MM/dd/yyyy hh:mm a').format(record.logDate.toDate())}',
                                                      style: const TextStyle(
                                                          fontSize: 12),
                                                    ),
                                                    Text(
                                                      'Item: ${record.itemName}',
                                                      style: const TextStyle(
                                                          fontSize: 12),
                                                    ),
                                                    Text(
                                                      'Amount: ₱${_moneyFormatter.format(record.currentCounter)}',
                                                      style: const TextStyle(
                                                          fontSize: 12),
                                                    ),
                                                    Text(
                                                      'DocID: ${record.docId}',
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        color: Colors.grey,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context),
                                              child: const Text('Cancel'),
                                            ),
                                            ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.red,
                                              ),
                                              onPressed: () {
                                                Navigator.pop(context);
                                                _deleteRecord(record);
                                              },
                                              child: const Text('Delete'),
                                            ),
                                            const SizedBox(width: 20),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                  // Vertical bar separator
                                  Container(
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    width: 1,
                                    height: 16,
                                    color: Colors.grey[400],
                                  ),
                                  // Date
                                  GestureDetector(
                                    onTap: () => _showEditDialog(
                                      record,
                                      'LogDate',
                                      'Date',
                                      formattedDate,
                                    ),
                                    child: Text(
                                      formattedDate,
                                      style: const TextStyle(
                                        fontSize: 9,
                                        color: Color.fromARGB(255, 68, 68, 68),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  // Amount
                                  GestureDetector(
                                    onTap: () => _showEditDialog(
                                      record,
                                      'CurrentCounter',
                                      'Amount',
                                      record.currentCounter,
                                    ),
                                    child: Text(
                                      '₱${_moneyFormatter.format(record.currentCounter)}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: bNegative
                                            ? const Color.fromARGB(
                                                255, 185, 57, 48)
                                            : const Color(0xFF0D47A1),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  // Item name and remarks
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => _showEditDialog(
                                        record,
                                        'ItemName',
                                        'Item Name',
                                        record.itemName,
                                      ),
                                      child: Text(
                                        '${record.itemName} by ${record.empName}: ${record.remarks}',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF263238),
                                        ),
                                      ),
                                    ),
                                  ),
                                  // pCF (Stocks)
                                  GestureDetector(
                                    onTap: () => _showEditDialog(
                                      record,
                                      'CurrentStocks',
                                      'Stocks',
                                      record.currentStocks,
                                    ),
                                    child: Text(
                                      'pCF ₱${_moneyFormatter.format(record.currentStocks)}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: bNegativePCF
                                            ? const Color.fromARGB(
                                                255, 185, 57, 48)
                                            : const Color(0xFF0D47A1),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 20),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // No data message
            if (_reviewData.isEmpty && _selectedStaffId != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 48,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No records found for selected staff',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
