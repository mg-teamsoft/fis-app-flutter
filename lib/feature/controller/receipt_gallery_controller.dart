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
  bool _canSelect(ModelReceipt receipt) =>
      receipt.receiptStatus.selectable &&
      !(_scanQueue?.automaticReceiptIds.contains(receipt.id) ?? false);
  QuickScanQueue? _scanQueue;
  Timer? _scanRefresh;
  String _scanSignature = '';
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final queue = context.read<QuickScanQueue?>();
    if (queue != _scanQueue) {
      _scanQueue?.removeListener(_scanChanged);
      _scanQueue = queue;
      queue?.addListener(_scanChanged);
      if (queue != null && !_readOnly) unawaited(queue.refreshJobs());
    }
  }

  void _scanChanged() {
    if (!mounted || _readOnly) return;
    _reconcileSelection();
    final signature =
        _scanQueue!.records
            .where((s) => s.receiptId != null)
            .map(
              (s) =>
                  '${s.receiptId}:${s.job?.receiptStatus.processingStatus}:${s.job?.receiptStatus.exportStatus}',
            )
            .join('|') +
        (_scanQueue!.jobs
            .where((j) => j.receiptId != null)
            .map(
              (j) =>
                  '${j.receiptId}:${j.receiptStatus.processingStatus}:${j.receiptStatus.exportStatus}',
            )
            .join('|'));
    if (signature != _scanSignature) {
      _scanSignature = signature;
      _scanRefresh?.cancel();
      _scanRefresh = Timer(const Duration(milliseconds: 500), () {
        if (mounted) unawaited(_loadReceipts());
      });
    }
    setState(() {});
  }

  void _reconcileSelection() {
    final allowed = _scope.where(_canSelect).map((r) => r.id).toSet();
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
    _selectedDateRange = null;
    _selectedCustomerId = widget.initialCustomerId;
    _appliedCustomerId = widget.initialCustomerId;
    _showOverlay = _searchQuery.isNotEmpty || _selectedDateRange != null;
    unawaited(_initializePage());
  }

  @override
  void dispose() {
    _scanRefresh?.cancel();
    _scanQueue?.removeListener(_scanChanged);
    _searchController.dispose();
    _scrollController.dispose();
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

  void _onSearchChanged(String query) {
    if (!mounted) return;
    setState(() {
      _searchQuery = query;
      _selectedIds.clear();
      _isSearching = false;
      _showOverlay = query.trim().isNotEmpty || _selectedDateRange != null;
      _filteredReceipts = _showOverlay
          ? _allReceipts
                .where(
                  (receipt) =>
                      _statusFilter.matches(receipt.receiptStatus) &&
                      ReceiptSearch.matches(
                        receipt,
                        query,
                        from: _selectedDateRange?.start,
                        through: _selectedDateRange?.end,
                      ),
                )
                .toList()
          : [];
    });
  }

  bool _openingCorrection = false;

  Future<void> _correctReceipt(ModelReceipt summary) async {
    if (_readOnly || _exporting || _openingCorrection) return;
    _openingCorrection = true;
    try {
      final detail = await _receiptApiService.getReceiptDetail(summary.id);
      if (!mounted) return;
      final saved = await showDialog<Object>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ReceiptEditDialog(id: summary.id, detail: detail),
      );
      if (saved != null && mounted) await _loadReceipts();
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Fiş açılamadı. Lütfen tekrar deneyin.'),
          ),
        );
      }
    } finally {
      _openingCorrection = false;
    }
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
