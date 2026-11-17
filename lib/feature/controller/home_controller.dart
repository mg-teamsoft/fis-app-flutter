part of '../page/home_page.dart';

mixin _ConnectionHome on State<PageHome> {
  late HomeService _homeService;
  late Future<ModelHome> _futureSummary;
  late ScrollController _scrollCtrl;
  late Size _size;
  late DateTime _date;
  late String _dateString;

  final List<String> _months = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];

  @override
  void initState() {
    super.initState();
    _homeService = HomeService();
    _scrollCtrl = ScrollController();
    final now = DateTime.now();
    _date = DateTime(now.year, now.month);
    _futureSummary = _homeService.fetchSummary(month: _date);
    _dateString = '${_months[_date.month - 1]} ${_date.year}';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _size = MediaQuery.of(context).size;
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  bool get _canGoBack {
    final now = DateTime.now();
    return _date.isAfter(DateTime(now.year, now.month - 12));
  }

  bool get _canGoForward {
    final now = DateTime.now();
    return _date.isBefore(DateTime(now.year, now.month));
  }

  void _changeMonth(int offset) {
    final next = DateTime(_date.year, _date.month + offset);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month)) ||
        next.isBefore(DateTime(now.year, now.month - 12))) {
      return;
    }
    setState(() {
      _date = next;
      _dateString = '${_months[_date.month - 1]} ${_date.year}';
      _futureSummary = _homeService.fetchSummary(month: _date);
    });
  }

  Future<void> _reload() async {
    if (!mounted) return;
    setState(() {
      _futureSummary = _homeService.fetchSummary(month: _date);
    });
    try {
      await _futureSummary;
    } on Exception catch (_) {
      // Swallow the error so the refresh animation can complete.
    }
  }
}
