part of '../../page/receipt_gallery_page.dart';

extension _GalleryExport on _ConnectionReceiptGallery {
  Widget _exportControls() {
    final scope = _scope;
    final selected = scope.where((r) => _selectedIds.contains(r.id)).toList();
    final total = selected.fold<double>(0, (sum, r) => sum + r.totalAmount);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final filter in ReceiptFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ChoiceChip(
                      label: Text(
                        '${filter.label} (${_allReceipts.where((receipt) => filter.matches(receipt.receiptStatus)).length})',
                      ),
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
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                if (!_readOnly)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () async {
                      await showDialog<void>(
                        context: context,
                        builder: (_) => const ReceiptJobsDialog(),
                      );
                      if (mounted) await _loadReceipts();
                    },
                    icon: const Icon(
                      Icons.format_list_bulleted,
                      size: 20,
                    ),
                    label: const Text('Tarama durumları'),
                  ),
                if (!_readOnly)
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          backgroundColor: _selectionMode
                              ? Colors.red.shade700
                              : context.colorScheme.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          disabledBackgroundColor: Colors.grey.shade300,
                          disabledForegroundColor: Colors.grey.shade600,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onPressed:
                            _exporting || _error != null || _isLoadingInitial
                            ? null
                            : () => _update(() {
                                _selectionMode = !_selectionMode;
                                _selectedIds.clear();
                              }),
                        icon: Icon(
                          _selectionMode
                              ? Icons.close
                              : Icons.check_box_outlined,
                          size: 20,
                        ),
                        label: Text(
                          _selectionMode ? 'Seçimden çık' : 'Seçim Yap',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (_selectionMode && !_readOnly) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.colorScheme.secondary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ReceiptExportActions(
                    exporting: _exporting,
                    selectedCount: _selectedIds.length,
                    summary:
                        '${_selectedIds.length}/100 seçili · ${NumberFormat.currency(locale: 'tr_TR', symbol: '₺').format(total)}',
                    onSelectAll:
                        _exporting ||
                            _error != null ||
                            _isSearching ||
                            _isLoadingInitial
                        ? null
                        : () {
                            _update(() {
                              _selectedIds.addAll(
                                scope
                                    .where(_canSelect)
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
                    onClear: _exporting
                        ? null
                        : () => _update(_selectedIds.clear),
                    onExport:
                        _exporting ||
                            _selectedIds.isEmpty ||
                            _error != null ||
                            _isLoadingInitial ||
                            _isSearching
                        ? null
                        : _exportSelected,
                  ),
                ],
              ),
            ),
          ],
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
          content: Text(
            '$legacyCount fişin eski aktarım geçmişi bilinmiyor. '
            'Bu fişler daha önce çalışma kitabınıza eklenmiş olabilir. '
            'Yeniden aktarım Excel’de mükerrer kayıt oluşturabilir. Devam etmek istiyor musunuz?',
          ),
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
      await _scanQueue?.refreshJobs();
      if (!mounted) return;
      final allowed = _scope.where(_canSelect).map((r) => r.id).toSet();
      ids.retainWhere(allowed.contains);
      if (ids.isEmpty) return;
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
                  for (final row in result.results.where(
                    (r) => r.status != 'success',
                  ))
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
              style: TextButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
              ),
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
              child: const Text('Excel Aç'),
            ),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }
}

class _ReceiptSelectionRow extends StatelessWidget {
  const _ReceiptSelectionRow({required this.receipt, required this.builder});
  final ModelReceipt receipt;
  final Widget Function(Widget? checkbox, Widget? guidance) builder;
  @override
  Widget build(BuildContext context) {
    final page = context.findAncestorStateOfType<_PageReceiptGalleryState>();
    final state = receipt.receiptStatus;
    final enabled =
        page != null &&
        !page._readOnly &&
        page._canSelect(receipt) &&
        receipt.id.isNotEmpty &&
        !page._exporting &&
        page._error == null &&
        !page._isLoadingInitial;
    final selecting = page?._selectionMode ?? false;
    Widget? checkbox = selecting && state.exportStatus != 'EXPORTED'
        ? Checkbox(
            value: page!._selectedIds.contains(receipt.id),
            onChanged: enabled
                ? (checked) {
                    if ((checked ?? false) && page._selectedIds.length >= 100) {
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
          )
        : null;
    final automatic =
        page?._scanQueue?.automaticReceiptIds.contains(receipt.id) ?? false;
    final canCorrect =
        !state.discarded &&
        !automatic &&
        !const [
          'EXPORTED',
          'EXPORTING',
          'OUTCOME_UNKNOWN',
        ].contains(state.exportStatus) &&
        (const ['REVIEW_REQUIRED', 'FAILED'].contains(state.processingStatus) ||
            const [
              'REQUIRED_FIELD',
              'INVALID_DATE',
              'INVALID_SOURCE_DATE',
              'INVALID_AMOUNT',
              'VAT_INCONSISTENT',
              'EXTRACTION_WARNING',
            ].contains(state.cannotExportReason));
    final reason = automatic
        ? 'Otomatik Excel aktarımı devam ediyor.'
        : canCorrect
        ? (state.processingError != null
              ? state.processingError!.userMessage
              : state.cannotExportReason != null &&
                    state.cannotExportReason != 'PROCESSING_NOT_COMPLETED'
              ? state.unavailableMessage
              : 'Excel’e aktarmadan önce bilgileri düzeltin.')
        : state.unavailableMessage;
    final canOpen =
        page != null &&
        !page._readOnly &&
        !page._exporting &&
        !page._isLoadingInitial;
    void open() {
      if (canCorrect) {
        unawaited(page!._correctReceipt(receipt));
      } else {
        unawaited(page!._openDetails(receipt));
      }
    }

    final guidance = selecting && !enabled
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InkWell(
              onTap: canOpen ? open : null,
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  const Icon(Icons.info_outline, size: 18),
                  Text(reason),
                  if (canOpen)
                    TextButton.icon(
                      onPressed: open,
                      icon: Icon(
                        canCorrect ? Icons.edit_outlined : Icons.arrow_forward,
                        size: 18,
                      ),
                      label: Text(canCorrect ? 'Düzelt' : 'Detayları gör'),
                    ),
                ],
              ),
            ),
          )
        : null;
    if (checkbox != null && !enabled && canOpen) {
      checkbox = Semantics(
        button: true,
        label: '$reason ${canCorrect ? "Düzelt" : "Detayları gör"}',
        child: GestureDetector(
          key: ValueKey('blocked-selection-${receipt.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: AbsorbPointer(child: checkbox),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        builder(checkbox, guidance),
        ReceiptStatusBadges(state: state),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Selection actions adapt to width; export stays beside the selection summary.
class _ReceiptExportActions extends StatelessWidget {
  const _ReceiptExportActions({
    required this.exporting,
    required this.selectedCount,
    required this.summary,
    this.onSelectAll,
    this.onClear,
    this.onExport,
  });
  final bool exporting;
  final int selectedCount;
  final String summary;
  final VoidCallback? onSelectAll;
  final VoidCallback? onClear;
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context) {
    final labels = [
      'Tüm aktarılabilirleri seç',
      'Seçimleri kaldır',
      if (exporting) '$selectedCount fiş aktarılıyor…' else "Excel'e aktar",
    ];
    final textStyle = Theme.of(context).textTheme.labelLarge!
        .copyWith(fontWeight: FontWeight.w600);
    final style = OutlinedButton.styleFrom(
      textStyle: textStyle,
      minimumSize: const Size(0, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      foregroundColor: Theme.of(context).colorScheme.primary,
    );
    final widths = labels.map((label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: textStyle),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
        maxLines: 1,
      )..layout();
      final width = painter.width.ceilToDouble() + 18 + 8 + 32 + 4;
      painter.dispose();
      return width;
    }).toList();
    final buttons = <Widget>[
      OutlinedButton.icon(
        style: style,
        onPressed: onSelectAll,
        icon: const Icon(Icons.done_all, size: 18),
        label: Text(labels[0], textAlign: TextAlign.center),
      ),
      OutlinedButton.icon(
        style: style.copyWith(
          foregroundColor: WidgetStatePropertyAll(
            Theme.of(context).colorScheme.onSurface,
          ),
        ),
        onPressed: onClear,
        icon: const Icon(Icons.close, size: 18),
        label: Text(labels[1], textAlign: TextAlign.center),
      ),
      FilledButton.icon(
        style: style.copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? Colors.grey.shade300
                : Colors.green.shade700,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? Colors.grey.shade600
                : Colors.white,
          ),
        ),
        onPressed: onExport,
        icon: const Icon(Icons.table_view_outlined, size: 18),
        label: Text(labels[2], textAlign: TextAlign.center),
      ),
    ];
    final selectionButtons = buttons.take(2).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >=
                widths
                    .take(2)
                    .fold<double>(8, (total, width) => total + width)) {
              return Row(
                children: [
                  for (
                    var index = 0;
                    index < selectionButtons.length;
                    index++
                  ) ...[
                    if (index > 0) const SizedBox(width: 8),
                    Expanded(
                      flex: widths[index].ceil(),
                      child: selectionButtons[index],
                    ),
                  ],
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                selectionButtons[0],
                const SizedBox(height: 8),
                selectionButtons[1],
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                summary,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: buttons[2],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
