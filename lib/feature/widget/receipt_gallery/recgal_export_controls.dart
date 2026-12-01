part of '../../page/receipt_gallery_page.dart';

extension _GalleryExport on _ConnectionReceiptGallery {
  Widget _exportControls() {
    final scope = _scope;
    final selected = scope.where((r) => _selectedIds.contains(r.id)).toList();
    final total = selected.fold<double>(0, (sum, r) => sum + r.totalAmount);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Yüklenen filtre kapsamı: ${scope.length} fiş · '
              '${scope.where((r) => r.receiptStatus.selectable).length} aktarılabilir · '
              '${scope.where((r) => r.receiptStatus.exportStatus == 'EXPORTED').length} aktarılmış'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final filter in ReceiptFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ChoiceChip(
                      label: Text(filter.label),
                      selected: _statusFilter == filter,
                      onSelected: _exporting
                          ? null
                          : (_) {
                              _update(() {
                                _statusFilter = filter;
                                _selectedIds.clear();
                              });
                              _onSearchChanged(_searchQuery);
                            },
                    ),
                  ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Listeyi yenile',
                onPressed: _exporting ? null : _loadReceipts,
                icon: const Icon(Icons.refresh),
              ),
              if (!_readOnly)
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const ReceiptJobsDialog(),
                  ),
                  child: const Text('OCR işlemleri'),
                ),
              if (!_readOnly)
                TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: _selectionMode
                        ? Colors.red.shade700
                        : Colors.blue.shade700,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.grey.shade300,
                    disabledForegroundColor: Colors.grey.shade600,
                  ),
                  onPressed: _exporting || _error != null || _isLoadingInitial
                      ? null
                      : () => _update(() {
                            _selectionMode = !_selectionMode;
                            _selectedIds.clear();
                          }),
                  child: Text(_selectionMode ? 'Seçimden çık' : 'Seç'),
                ),
              if (_selectionMode && !_readOnly) ...[
                TextButton(
                  onPressed: _exporting ||
                          _error != null ||
                          _isSearching ||
                          _isLoadingInitial
                      ? null
                      : () {
                          _update(() {
                            _selectedIds.addAll(
                              scope
                                  .where((r) => r.receiptStatus.selectable)
                                  .map((r) => r.id)
                                  .where(
                                    (id) =>
                                        id.isNotEmpty &&
                                        !_selectedIds.contains(id),
                                  )
                                  .toSet()
                                  .take(100 - _selectedIds.length),
                            );
                            _reconcileSelection();
                          });
                        },
                  child: const Text('Tüm aktarılabilirleri seç (en fazla 100)'),
                ),
                TextButton(
                  onPressed:
                      _exporting ? null : () => _update(_selectedIds.clear),
                  child: const Text('Seçimleri kaldır'),
                ),
                Text(
                  '${_selectedIds.length}/100 seçili · ${NumberFormat.currency(locale: 'tr_TR', symbol: '₺').format(total)}',
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _exporting ||
                          _selectedIds.isEmpty ||
                          _error != null ||
                          _isLoadingInitial ||
                          _isSearching
                      ? null
                      : _exportSelected,
                  icon: const Icon(Icons.table_view_outlined),
                  label: Text(
                    _exporting
                        ? '${_selectedIds.length} fiş aktarılıyor…'
                        : "Excel'e aktar",
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _exportSelected() async {
    if (_exporting || _readOnly || _error != null) return;
    _reconcileSelection();
    if (_selectedIds.isEmpty) {
      _update(() {});
      return;
    }
    final ids = _selectedIds.toList();
    _update(() => _exporting = true);
    final legacyCount = _scope
        .where(
          (receipt) =>
              ids.contains(receipt.id) &&
              receipt.receiptStatus.exportStatus == 'UNKNOWN',
        )
        .length;
    if (legacyCount > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Eski fişleri aktarma onayı'),
          content: Text('$legacyCount fişin eski aktarım geçmişi bilinmiyor. '
              'Bu fişler daha önce çalışma kitabınıza eklenmiş olabilir. '
              'Yeniden aktarım Excel’de mükerrer kayıt oluşturabilir. Devam etmek istiyor musunuz?'),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.blue.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Anladım, Aktar'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (confirmed != true) {
        _update(() => _exporting = false);
        return;
      }
    }
    ReceiptExportReport? report;
    var uncertain = false;
    try {
      report = await _receiptApiService.exportReceipts(ids);
    } on Exception {
      uncertain = true;
    } finally {
      // Refresh even on timeout/500. Never repeat a POST automatically.
      if (mounted) await _loadReceipts();
      if (mounted) {
        _update(() {
          _exporting = false;
          _selectedIds.clear();
        });
      }
    }
    if (!mounted) return;
    final result = report;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excel aktarım sonucu'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Seçilen: ${ids.length}'),
                if (uncertain)
                  const Text(
                    'Aktarım sonucu doğrulanamadı. Bazı fişler aktarılmış olabilir. Güncel listeyi kontrol edin; durum belirsizse aktarımı tekrar göndermeyin.',
                  ),
                if (result != null) ...[
                  Text(
                    'Başarılı: ${result.count('success')} · Başarısız: ${result.count('failed')} · Atlanan: ${result.count('skipped')}',
                  ),
                  if (result.busy) Text(receiptErrorMessage('WORKBOOK_BUSY')),
                  for (final row
                      in result.results.where((r) => r.status != 'success'))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${row.id} · ${row.status == 'skipped' ? 'Atlandı' : 'Başarısız'}\n${row.userMessage}',
                      ),
                    ),
                  if (result.results.length < ids.length)
                    const Text(
                      'Bazı fişlerin sonucu eksik. Güncel durumlarını doğrulayın.',
                    ),
                  if (result.filePath != null)
                    const Text(
                      'Dosya, mevcut çalışma kitabınızın tamamını içerir.',
                    ),
                ],
                if (_error != null)
                  const Text(
                    'Liste yenilenemedi. Yeniden seçim yapmadan önce listeyi yenileyin.',
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if (result?.filePath != null)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  final downloader = FileDownloadService();
                  final path = await downloader.downloadToTemp(
                    result!.filePath!,
                    fileName: 'Fis_Listesi.xlsx',
                  );
                  await downloader.openLocal(path);
                } on Exception {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Dosya açılamadı. Excel Dosyaları sayfasından tekrar indirebilirsiniz.',
                        ),
                      ),
                    );
                  }
                }
              },
              child: const Text('Çalışma kitabını aç'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }
}

class _ReceiptSelectionRow extends StatelessWidget {
  const _ReceiptSelectionRow({required this.receipt, required this.child});
  final ModelReceipt receipt;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final page = context.findAncestorStateOfType<_PageReceiptGalleryState>();
    final state = receipt.receiptStatus;
    final enabled = page != null &&
        !page._readOnly &&
        state.selectable &&
        receipt.id.isNotEmpty &&
        !page._exporting &&
        page._error == null &&
        !page._isLoadingInitial;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (page?._selectionMode ?? false)
          Row(
            children: [
              Checkbox(
                value: page!._selectedIds.contains(receipt.id),
                onChanged: enabled
                    ? (checked) {
                        if ((checked ?? false) &&
                            page._selectedIds.length >= 100) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('En fazla 100 fiş seçebilirsiniz.'),
                            ),
                          );
                          return;
                        }
                        page._update(() {
                          if (checked ?? false) {
                            page._selectedIds.add(receipt.id);
                          } else {
                            page._selectedIds.remove(receipt.id);
                          }
                        });
                      }
                    : null,
              ),
              if (!state.selectable)
                Expanded(child: Text(state.unavailableMessage)),
            ],
          ),
        child,
        ReceiptStatusBadges(state: state),
        const SizedBox(height: 12),
      ],
    );
  }
}
