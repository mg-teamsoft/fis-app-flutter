part of '../page/gallery_upload_page.dart';

mixin _ConnectionGalleryUpload on State<PageGalleryUpload> {
  XFile? _picked;
  Uint8List? _pickedBytes;
  bool _uploading = false;
  final _uploader = UploadService();

  late Image? _img;

  @override
  void initState() {
    super.initState();
    _img = _picked != null
        ? kIsWeb
              ? (_pickedBytes != null ? Image.memory(_pickedBytes!) : null)
              : Image.file(File(_picked!.path))
        : null;
  }

  Future<void> _pick() async {
    late XFile? file;
    try {
      file = await ReceiptService.pickFromGallery(context);
    } on Exception catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Görsel hazırlanamadı: $e')),
        );
      }
      return;
    }
    Uint8List? bytes;

    if (kIsWeb && file != null) {
      bytes = await file.readAsBytes();
    }

    if (!mounted) return;
    setState(() {
      _picked = file;
      _pickedBytes = bytes;
    });
    if (file == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: ThemeTypography.bodyLarge(
            context,
            'Herhangi bir görsel seçilmedi',
            color: context.theme.warning,
            weight: FontWeight.w700,
          ),
        ),
      );
    }
  }

  Future<void> _upload() async {
    if (_uploading || _picked == null) return;
    setState(() => _uploading = true);

    final res = await _uploader.uploadReceiptImage(_picked!);

    if (!mounted) return;
    setState(() => _uploading = false);

    if (res.discarded) {
      setState(() {
        _picked = null;
        _pickedBytes = null;
        _img = null;
      });
    }
    for (final result in res.responses.isEmpty ? [res] : res.responses) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: ThemeTypography.bodyLarge(
            context,
            result.message,
            color: result.discarded
                ? context.colorScheme.onInverseSurface
                : result.success
                ? context.theme.success
                : context.theme.error,
            weight: FontWeight.w700,
          ),
        ),
      );
    }
  }
}
