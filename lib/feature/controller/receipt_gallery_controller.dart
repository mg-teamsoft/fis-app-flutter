part of '../page/receipt_gallery_page.dart';

mixin _ConnectionReceiptGallery on State<PageReceiptGallery> {
  void _update(VoidCallback action) => setState(action);
  ReceiptFilter _statusFilter = ReceiptFilter.all;
  final Set<String> _selectedIds = {};
  bool _selectionMode = false;
  bool _exporting = false;
  int _loadGeneration = 0;
  bool get _readOnly =>
      _appliedCustomerId != null || widget.initialCustomerId != null;
  List<ModelReceipt> get _scope =>
      (_showOverlay ? _filteredReceipts : _allReceipts)
          .where((r) => _statusFilter.matches(r.receiptStatus))
          .toList();
  void _reconcileSelection() {
    final allowed = _scope
        .where((r) => r.receiptStatus.selectable)
        .map((r) => r.id)
        .toSet();
    _selectedIds.retainAll(allowed);
    if (_readOnly) _selectedIds.clear();
  }

  late ReceiptApiService _receiptApiService;
  late CustomerService _customerService;
  late bool _isLoadingInitial;
  late bool _isLoadingCustomers;
  late String? _error;
  late List<ModelReceipt> _allReceipts;
  late List<CustomerListItemDto> _customerItems;

  // Search state
  late TextEditingController _searchController;
  late ScrollController _scrollController;
  late String _searchQuery;
  late bool _isSearching;
  late List<ModelReceipt> _filteredReceipts;
  late Timer? _debounce;
  late DateTimeRange? _selectedDateRange;
  late String? _selectedCustomerId;
  late String? _appliedCustomerId;
  late bool _showOverlay;

  @override
  void initState() {
    super.initState();
    _receiptApiService = ReceiptApiService();
    _customerService = CustomerService();
    _isLoadingInitial = true;
    _isLoadingCustomers = false;
    _error = null;
    _allReceipts = [];
    _customerItems = [];
    _searchController = TextEditingController();
    _scrollController = ScrollController();
    _searchQuery = '';
    _isSearching = false;
    _filteredReceipts = [];
    _debounce = null;
    _selectedDateRange = null;
    _selectedCustomerId = widget.initialCustomerId;
    _appliedCustomerId = widget.initialCustomerId;
    _showOverlay = _searchQuery.isNotEmpty || _selectedDateRange != null;
    unawaited(_initializePage());
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _initializePage() async {
    await Future.wait([_loadReceipts(), _loadCustomers()]);
  }

  Future<void> _loadCustomers() async {
    setState(() {
      _isLoadingCustomers = true;
    });
    try {
      final customers = await _customerService.fetchCustomers();
      if (!mounted) return;
      setState(() {
        _customerItems = customers;
        _selectedCustomerId =
            customers.any((item) => item.id == _selectedCustomerId)
                ? _selectedCustomerId
                : null;
        _appliedCustomerId =
            customers.any((item) => item.id == _appliedCustomerId)
                ? _appliedCustomerId
                : null;
        _isLoadingCustomers = false;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _customerItems = [];
        _selectedCustomerId = null;
        _appliedCustomerId = null;
        _isLoadingCustomers = false;
      });
    }
  }

  Future<void> _loadReceipts() async {
    final generation = ++_loadGeneration;
    setState(() {
      _selectedIds.clear();
      _isLoadingInitial = true;
      _error = null;
    });
    try {
      final receipts = await _receiptApiService.listReceipts(
        customerId: _appliedCustomerId,
        refreshMissingEligibility: true,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _allReceipts = receipts;
        _isLoadingInitial = false;
      });
      _onSearchChanged(_searchQuery);
    } on Exception {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = 'Fiş listesi yenilenemedi. Tekrar deneyin.';
        _isLoadingInitial = false;
      });
    }
  }

  Future<void> _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: _selectedDateRange,
      saveText: 'Seç',
      cancelText: 'İptal',
      helpText: 'Tarih Aralığı Seçin',
    );
    if (picked != null && picked != _selectedDateRange) {
      setState(() {
        _selectedDateRange = picked;
      });
      _onSearchChanged(_searchQuery); // Trigger search again
    }
  }

  void _clearDateRange() {
    setState(() {
      _selectedDateRange = null;
    });
    _onSearchChanged(_searchQuery);
  }

  void _onCustomerChanged(String? customerId) {
    setState(() {
      _selectedCustomerId = customerId;
    });
  }

  Future<void> _applyCustomerSelection() async {
    if (_selectedCustomerId == _appliedCustomerId) {
      return;
    }

    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
      _appliedCustomerId = _selectedCustomerId;
    });
    await _loadReceipts();
  }

  bool _fuzzyMatch(String pattern, String str) {
    if (pattern.isEmpty) return true;
    var patternIdx = 0;
    var strIdx = 0;
    final pLen = pattern.length;
    final sLen = str.length;

    while (patternIdx < pLen && strIdx < sLen) {
      if (pattern[patternIdx] == str[strIdx]) {
        patternIdx++;
      }
      strIdx++;
    }
    return patternIdx == pLen;
  }

  void _onSearchChanged(String query) {
    if (query.isEmpty && _selectedDateRange == null) {
      _debounce?.cancel();
      setState(() {
        _searchQuery = query;
        _selectedIds.clear();
        _filteredReceipts = [];
        _isSearching = false;
        _showOverlay = false;
      });
      return;
    }
    setState(() {
      _searchQuery = query;
      _selectedIds.clear();
      _isSearching = true;
      _showOverlay = query.isNotEmpty || _selectedDateRange != null;
    });

    if (_debounce?.isActive ?? false) _debounce!.cancel();

    // Simulate search delay to show loading indicator
    _debounce = Timer(const Duration(milliseconds: 600), () {
      if (query.isEmpty && _selectedDateRange == null) {
        setState(() {
          _filteredReceipts = [];
          _isSearching = false;
          _showOverlay = false;
        });
        return;
      }

      final lowerQuery = query.toLowerCase();
      final searchDateFormatter = DateFormat('d MMMM yyyy', 'tr_TR');

      setState(() {
        _filteredReceipts = _allReceipts.where((receipt) {
          var passesDateRange = true;
          if (_selectedDateRange != null) {
            final date = receipt.transactionDate;
            if (date == null) {
              passesDateRange = false;
            } else {
              final start = _selectedDateRange!.start;
              final end = _selectedDateRange!.end;
              final dateDay = DateTime(date.year, date.month, date.day);
              final startDay = DateTime(start.year, start.month, start.day);
              final endDay = DateTime(end.year, end.month, end.day);
              passesDateRange = dateDay.compareTo(startDay) >= 0 &&
                  dateDay.compareTo(endDay) <= 0;
            }
          }
          if (!passesDateRange ||
              !_statusFilter.matches(receipt.receiptStatus)) {
            return false;
          }

          if (query.isEmpty) return true;

          final nameMatch =
              _fuzzyMatch(lowerQuery, receipt.businessName.toLowerCase());
          final amountMatch =
              _fuzzyMatch(lowerQuery, receipt.totalAmount.toString());

          var dateMatch = false;
          if (receipt.transactionDate != null) {
            final dateStr = searchDateFormatter
                .format(receipt.transactionDate!)
                .toLowerCase();
            dateMatch = _fuzzyMatch(lowerQuery, dateStr);
          }

          return nameMatch ||
              amountMatch ||
              dateMatch ||
              _fuzzyMatch(lowerQuery, receipt.receiptNumber.toLowerCase());
        }).toList();
        _isSearching = false;
        _showOverlay = _searchQuery.isNotEmpty || _selectedDateRange != null;
      });
    });
  }

  Future<void> _openDetails(ModelReceipt summary) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PageReceiptDetail(
          receiptId: summary.id,
          customerUserId: _appliedCustomerId,
        ),
      ),
    );
    if (mounted) await _loadReceipts();
  }
}
