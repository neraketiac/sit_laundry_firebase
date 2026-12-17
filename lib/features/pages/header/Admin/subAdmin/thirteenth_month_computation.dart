import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:laundry_firebase/core/global/variables.dart';
import 'package:laundry_firebase/core/services/firebase_service.dart';

class ThirteenthMonthComputationPage extends StatefulWidget {
  const ThirteenthMonthComputationPage({super.key});

  @override
  State<ThirteenthMonthComputationPage> createState() =>
      _ThirteenthMonthComputationPageState();
}

class _ThirteenthMonthComputationPageState
    extends State<ThirteenthMonthComputationPage> {
  final TextEditingController _yearController =
      TextEditingController(text: DateTime.now().year.toString());
  String? _selectedStaffId;
  String? _selectedStaffName;
  List<MapEntry<String, String>> _staffList = [];
  bool _isLoading = false;
  bool _hasGenerated = false;

  // Computation results - Monthly breakdown by income type
  Map<String, Map<int, double>> _monthlyIncomeByType =
      {}; // month -> {itemUniqueId -> amount}
  Map<String, double> _monthlyDeductions = {};

  // Store records by month and category for detail view
  Map<String, Map<int, List<Map<String, dynamic>>>> _recordsByMonthAndCategory =
      {};

  // Annual totals
  Map<int, double> _annualIncomeByType = {}; // itemUniqueId -> total
  double _totalAnnualIncome = 0;
  double _totalAnnualDeductions = 0;
  double _netAnnualIncome = 0;
  double _thirteenthMonthPay = 0;

  // Income type labels
  Map<int, String> _incomeTypeLabels = {
    4406: 'Base Salary',
    4401: 'Cash In',
    4403: 'Funds In',
    10016: 'Bonus',
    4405: 'Laundry Bonus',
    9999: 'Other',
  };

  final List<String> _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December'
  ];

  final _moneyFormatter = NumberFormat("#,##0.00");

  @override
  void initState() {
    super.initState();
    _loadStaffList();
  }

  Future<void> _loadStaffList() async {
    try {
      // Use mapEmpId from global variables to get all staff
      setState(() {
        _staffList = mapEmpId.entries.toList();
        // Filter out special IDs if needed
        _staffList = _staffList
            .where((e) => e.key != '1313#' && e.key != '1616#')
            .toList();
      });
    } catch (e) {
      _showErrorDialog('Failed to load staff list: $e');
    }
  }

  Future<void> _generateThirteenthMonth() async {
    if (_selectedStaffId == null || _selectedStaffId!.isEmpty) {
      _showErrorDialog('Please select a staff member');
      return;
    }

    if (_yearController.text.isEmpty) {
      _showErrorDialog('Please enter a year');
      return;
    }

    setState(() {
      _isLoading = true;
      _hasGenerated = false;
    });

    try {
      int year = int.parse(_yearController.text);
      final startDate = DateTime(year, 1, 1);
      final endDate = DateTime(year, 12, 31, 23, 59, 59);

      // Initialize monthly data structures
      _monthlyIncomeByType = {};
      _monthlyDeductions = {};
      _annualIncomeByType = {};
      _totalAnnualIncome = 0;
      _totalAnnualDeductions = 0;
      _recordsByMonthAndCategory = {}; // Clear records

      for (String month in _months) {
        _monthlyIncomeByType[month] = {};
        _monthlyDeductions[month] = 0;
        _recordsByMonthAndCategory[month] = {};
      }

      // ═══════════════════════════════════════════════════════════════════════
      // FETCH ALL RECORDS FOR THE YEAR (no ItemUniqueId filter)
      // ═══════════════════════════════════════════════════════════════════════
      final allSnap = await FirebaseService.employeeFirestore
          .collection('EmployeeHist_$year')
          .where('EmpId', isEqualTo: _selectedStaffId)
          .where('LogDate',
              isGreaterThanOrEqualTo: Timestamp.fromDate(startDate))
          .where('LogDate', isLessThanOrEqualTo: Timestamp.fromDate(endDate))
          .get();

      // Process all records
      for (final doc in allSnap.docs) {
        final data = doc.data();

        final raw = data['CurrentCounter'];
        if (raw == null) continue;

        final amount = (raw is num
            ? raw.toDouble()
            : double.tryParse(raw.toString()) ?? 0);
        if (amount == 0) continue;

        // Use LogDate directly (no AutoSalaryDate logic needed for yearly snapshots)
        final logDate = (data['LogDate'] as Timestamp?)?.toDate();

        if (logDate == null || logDate.year != year) continue;

        final month = _months[logDate.month - 1];
        final itemUniqueId = data['ItemUniqueId'] as int?;

        // Categorize by amount sign (positive/negative)
        if (amount > 0) {
          // POSITIVE AMOUNTS: Salary or Bonus
          int categoryId;

          if (itemUniqueId == 4406) {
            // Salary payment
            categoryId = 4406; // Base Salary
          } else {
            // All other positive amounts = Bonus
            categoryId = 10016;
          }

          if (!_monthlyIncomeByType[month]!.containsKey(categoryId)) {
            _monthlyIncomeByType[month]![categoryId] = 0;
          }
          _monthlyIncomeByType[month]![categoryId] =
              (_monthlyIncomeByType[month]![categoryId])! + amount;

          // Store record for detail view
          if (!_recordsByMonthAndCategory[month]!.containsKey(categoryId)) {
            _recordsByMonthAndCategory[month]![categoryId] = [];
          }
          _recordsByMonthAndCategory[month]![categoryId]!.add({
            'date': logDate,
            'amount': amount,
            'reference': data['Reference'] ?? 'N/A',
            'description': data['Description'] ?? 'N/A',
            'docId': doc.id,
          });
        } else if (amount < 0) {
          // NEGATIVE AMOUNTS: Deductions
          _monthlyDeductions[month] = (_monthlyDeductions[month] ?? 0) + amount;

          // Store record for deductions
          if (!_recordsByMonthAndCategory[month]!.containsKey(9999)) {
            _recordsByMonthAndCategory[month]![9999] = [];
          }
          _recordsByMonthAndCategory[month]![9999]!.add({
            'date': logDate,
            'amount': amount,
            'reference': data['Reference'] ?? 'N/A',
            'description': data['Description'] ?? 'N/A',
            'docId': doc.id,
          });
        }
      }

      // Calculate annual totals by income type
      for (var month in _monthlyIncomeByType.values) {
        for (var entry in month.entries) {
          final itemUniqueId = entry.key;
          final amount = entry.value;
          _annualIncomeByType[itemUniqueId] =
              (_annualIncomeByType[itemUniqueId] ?? 0) + amount;
          _totalAnnualIncome += amount;
        }
      }

      // Calculate total deductions (all negative)
      _totalAnnualDeductions =
          _monthlyDeductions.values.fold(0, (sum, val) => sum + val);

      // Net annual income (all income types + deductions which are negative)
      _netAnnualIncome = _totalAnnualIncome + _totalAnnualDeductions;

      // 13th Month Pay: (Base Salary only) / 12
      double thirteenthMonthBasis = (_annualIncomeByType[4406] ?? 0);
      _thirteenthMonthPay = thirteenthMonthBasis / 12;

      setState(() {
        _hasGenerated = true;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error generating 13th month pay: $e');
      _showErrorDialog('Error generating 13th month pay: $e');
      setState(() {
        _isLoading = false;
      });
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

  void _showDetailPage(String month, int categoryId) {
    final records = _recordsByMonthAndCategory[month]?[categoryId] ?? [];
    final categoryLabel = _incomeTypeLabels[categoryId] ?? 'Other';

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _DetailPage(
          month: month,
          categoryLabel: categoryLabel,
          records: records,
          staffName: _selectedStaffName ?? 'Unknown',
          year: _yearController.text,
          moneyFormatter: _moneyFormatter,
        ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('13th Month Pay Computation'),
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
                    // Staff Dropdown
                    DropdownButtonFormField<String>(
                      value: _selectedStaffId,
                      onChanged: (value) {
                        setState(() {
                          _selectedStaffId = value;
                          _selectedStaffName = _staffList
                              .firstWhere((s) => s.key == value,
                                  orElse: () => MapEntry('', ''))
                              .value;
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
                    const SizedBox(height: 20),
                    // Generate Button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isLoading ? null : _generateThirteenthMonth,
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
                            : const Icon(Icons.calculate),
                        label: Text(
                          _isLoading
                              ? 'Generating...'
                              : 'Generate 13th Month Pay',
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

            // RESULTS SECTION - Only show if generated
            if (_hasGenerated) ...[
              // MONTHLY BREAKDOWN
              Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Monthly Breakdown - $_selectedStaffName ($_yearController.text)',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 16),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: [
                            const DataColumn(
                              label: Text(
                                'Month',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                            ..._incomeTypeLabels.entries.map((e) => DataColumn(
                                  label: Text(
                                    e.value,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12),
                                  ),
                                  numeric: true,
                                )),
                            const DataColumn(
                              label: Text(
                                'Total Income',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              numeric: true,
                            ),
                            const DataColumn(
                              label: Text(
                                'Deductions',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              numeric: true,
                            ),
                            const DataColumn(
                              label: Text(
                                'Net',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              numeric: true,
                            ),
                            const DataColumn(
                              label: Text(
                                '13th Income',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 11),
                              ),
                              numeric: true,
                            ),
                            const DataColumn(
                              label: Text(
                                '13th Deduction',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 11),
                              ),
                              numeric: true,
                            ),
                          ],
                          rows: [
                            ..._months.map((month) {
                              final incomeByType =
                                  _monthlyIncomeByType[month] ?? {};
                              final deduction = _monthlyDeductions[month] ?? 0;

                              // Calculate total income for the month
                              double totalMonthlyIncome = 0;
                              for (var amount in incomeByType.values) {
                                totalMonthlyIncome += amount;
                              }

                              final net = totalMonthlyIncome + deduction;

                              return DataRow(
                                cells: [
                                  DataCell(Text(month)),
                                  // Income by type columns
                                  ..._incomeTypeLabels.entries.map((typeEntry) {
                                    final itemUniqueId = typeEntry.key;
                                    final amount =
                                        incomeByType[itemUniqueId] ?? 0;
                                    return DataCell(
                                      GestureDetector(
                                        onTap: amount > 0
                                            ? () => _showDetailPage(
                                                month, itemUniqueId)
                                            : null,
                                        child: Text(
                                          amount > 0
                                              ? '₱${_moneyFormatter.format(amount)}'
                                              : '-',
                                          style: TextStyle(
                                            color: amount > 0
                                                ? Colors.green
                                                : Colors.grey,
                                            fontWeight: FontWeight.w500,
                                            fontSize: 11,
                                            decoration: amount > 0
                                                ? TextDecoration.underline
                                                : null,
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                  // Total income
                                  DataCell(
                                    Text(
                                      '₱${_moneyFormatter.format(totalMonthlyIncome)}',
                                      style: const TextStyle(
                                          color: Colors.green,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  // Deductions
                                  DataCell(
                                    Text(
                                      '₱${_moneyFormatter.format(deduction)}',
                                      style: const TextStyle(
                                          color: Colors.red,
                                          fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                  // Net
                                  DataCell(
                                    Text(
                                      '₱${_moneyFormatter.format(net)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: net >= 0
                                            ? Colors.green
                                            : Colors.red,
                                      ),
                                    ),
                                  ),
                                  // 13th Month Income (Total Income / 12)
                                  DataCell(
                                    Text(
                                      '₱${_moneyFormatter.format(totalMonthlyIncome / 12)}',
                                      style: const TextStyle(
                                          color: Colors.blue,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 11),
                                    ),
                                  ),
                                  // 13th Month Deduction (Deduction / 12)
                                  DataCell(
                                    Text(
                                      '₱${_moneyFormatter.format(deduction / 12)}',
                                      style: const TextStyle(
                                          color: Colors.orange,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 11),
                                    ),
                                  ),
                                ],
                              );
                            }),
                            // SUMMARY ROW
                            DataRow(
                              cells: [
                                DataCell(Text(
                                  'TOTAL',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                )),
                                // Totals for each income type
                                ..._incomeTypeLabels.entries.map((typeEntry) {
                                  final itemUniqueId = typeEntry.key;
                                  final totalAmount =
                                      _annualIncomeByType[itemUniqueId] ?? 0;
                                  return DataCell(
                                    Text(
                                      totalAmount > 0
                                          ? '₱${_moneyFormatter.format(totalAmount)}'
                                          : '-',
                                      style: const TextStyle(
                                          color: Colors.green,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11),
                                    ),
                                  );
                                }),
                                // Total annual income
                                DataCell(
                                  Text(
                                    '₱${_moneyFormatter.format(_totalAnnualIncome)}',
                                    style: const TextStyle(
                                        color: Colors.green,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12),
                                  ),
                                ),
                                // Total annual deductions
                                DataCell(
                                  Text(
                                    '₱${_moneyFormatter.format(_totalAnnualDeductions)}',
                                    style: const TextStyle(
                                        color: Colors.red,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12),
                                  ),
                                ),
                                // Total net annual
                                DataCell(
                                  Text(
                                    '₱${_moneyFormatter.format(_netAnnualIncome)}',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: _netAnnualIncome >= 0
                                            ? Colors.green
                                            : Colors.red,
                                        fontSize: 12),
                                  ),
                                ),
                                // 13th Month Income total
                                DataCell(
                                  Text(
                                    '₱${_moneyFormatter.format(_totalAnnualIncome / 12)}',
                                    style: const TextStyle(
                                        color: Colors.blue,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12),
                                  ),
                                ),
                                // 13th Month Deduction total
                                DataCell(
                                  Text(
                                    '₱${_moneyFormatter.format(_totalAnnualDeductions / 12)}',
                                    style: const TextStyle(
                                        color: Colors.orange,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // ANNUAL SUMMARY
              Card(
                elevation: 2,
                color: isDark
                    ? Colors.deepPurple.shade900.withOpacity(0.3)
                    : Colors.deepPurple.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Annual Summary',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 20),
                      // Income by type breakdown
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.green.shade200),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Total Income Breakdown:',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 10),
                            ..._incomeTypeLabels.entries.map((typeEntry) {
                              final itemUniqueId = typeEntry.key;
                              final label = typeEntry.value;
                              final amount =
                                  _annualIncomeByType[itemUniqueId] ?? 0;
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '  • $label:',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    Text(
                                      '₱${_moneyFormatter.format(amount)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w500,
                                        color: Colors.green,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                            const SizedBox(height: 8),
                            const Divider(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Total Income (All Types):',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  '₱${_moneyFormatter.format(_totalAnnualIncome)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildSummaryRow(
                        label: 'Total Deductions',
                        amount: _totalAnnualDeductions,
                        color: Colors.red,
                      ),
                      const Divider(height: 24),
                      _buildSummaryRow(
                        label: 'Net Annual Income',
                        amount: _netAnnualIncome,
                        color:
                            _netAnnualIncome >= 0 ? Colors.green : Colors.red,
                        isBold: true,
                      ),
                      const SizedBox(height: 12),
                      _buildSummaryRow(
                        label: 'Average Monthly Income',
                        amount: _netAnnualIncome / 12,
                        color: Colors.blue,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // 13TH MONTH COMPUTATION
              Card(
                elevation: 3,
                color: Colors.amber.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '13th Month Pay Computation',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Colors.amber.shade900,
                            ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber, width: 1),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Formula:',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Net Annual Income ÷ 12 Months',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade700,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '₱${_moneyFormatter.format(_netAnnualIncome)} ÷ 12 = ₱${_moneyFormatter.format(_thirteenthMonthPay)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade100,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: Colors.amber.shade700, width: 2),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Text(
                              '13TH MONTH PAY',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '₱${_moneyFormatter.format(_thirteenthMonthPay)}',
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: Colors.amber.shade900,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Based on Net Annual Income',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // ACTION BUTTONS
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        // TODO: Implement print functionality
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Print feature coming soon')),
                        );
                      },
                      icon: const Icon(Icons.print),
                      label: const Text('Print'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.grey,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        // TODO: Implement export functionality
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Export feature coming soon')),
                        );
                      },
                      icon: const Icon(Icons.download),
                      label: const Text('Export'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        // TODO: Implement save to draft functionality
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Save feature coming soon')),
                        );
                      },
                      icon: const Icon(Icons.save),
                      label: const Text('Save'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                      ),
                    ),
                  ),
                ],
              ),
            ],

            // No data message
            if (_hasGenerated && _monthlyIncomeByType.isEmpty)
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
                        'No coverage data found for selected staff and year',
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

  Widget _buildSummaryRow({
    required String label,
    required double amount,
    required Color color,
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: isBold ? 16 : 14,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
          ),
        ),
        Text(
          '₱${_moneyFormatter.format(amount)}',
          style: TextStyle(
            fontSize: isBold ? 18 : 14,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _DetailPage extends StatelessWidget {
  final String month;
  final String categoryLabel;
  final List<Map<String, dynamic>> records;
  final String staffName;
  final String year;
  final NumberFormat moneyFormatter;

  const _DetailPage({
    required this.month,
    required this.categoryLabel,
    required this.records,
    required this.staffName,
    required this.year,
    required this.moneyFormatter,
  });

  @override
  Widget build(BuildContext context) {
    final totalAmount =
        records.fold<double>(0, (sum, r) => sum + (r['amount'] as double));

    return Scaffold(
      appBar: AppBar(
        title: Text('$month - $categoryLabel Details'),
        elevation: 0,
      ),
      body: Column(
        children: [
          // Header Card
          Container(
            color: Colors.deepPurple.shade50,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  staffName,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          month,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey.shade600,
                          ),
                        ),
                        Text(
                          year,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Category',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                        ),
                        Text(
                          categoryLabel,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.amber.shade700),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        'Total Amount',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '₱${moneyFormatter.format(totalAmount.abs())}',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: totalAmount >= 0
                              ? Colors.green.shade700
                              : Colors.red.shade700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${records.length} transaction(s)',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Records List
          Expanded(
            child: records.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.receipt,
                          size: 48,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No transactions found',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: records.length,
                    itemBuilder: (context, index) {
                      final record = records[index];
                      final date = record['date'] as DateTime;
                      final amount = record['amount'] as double;
                      final reference = record['reference'] as String;
                      final description = record['description'] as String;

                      return Card(
                        elevation: 1,
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        DateFormat('MMM dd, yyyy').format(date),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        DateFormat('hh:mm a').format(date),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '₱${moneyFormatter.format(amount.abs())}',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: amount >= 0
                                          ? Colors.green.shade700
                                          : Colors.red.shade700,
                                    ),
                                  ),
                                ],
                              ),
                              if (description.isNotEmpty &&
                                  description != 'N/A')
                                Padding(
                                  padding:
                                      const EdgeInsets.only(top: 8, bottom: 4),
                                  child: Text(
                                    'Description: $description',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                ),
                              if (reference.isNotEmpty && reference != 'N/A')
                                Text(
                                  'Reference: $reference',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
