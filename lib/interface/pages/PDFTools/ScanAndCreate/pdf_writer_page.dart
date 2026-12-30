/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:gap/gap.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdfhawk/logic/services/writer_archive.dart';
import 'package:path/path.dart' as p;
import 'package:pdfhawk/data/res/utils.dart';
import 'package:pdfhawk/logic/services/storage_service.dart';
import 'package:pdfhawk/logic/services/writer_pdf_export.dart';
import 'package:pdfhawk/interface/globals/writer_margins.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:pdfhawk/data/models/writer_document_model.dart';
import 'package:pdfhawk/data/models/writer_element.dart';
import 'package:pdfhawk/data/models/writer_layout.dart';
import 'package:pdfhawk/data/res/enum.dart';
import 'package:pdfhawk/interface/builders/local_image_builder.dart';
import 'package:pdfhawk/interface/builders/shape_embed_builder.dart';
import 'package:pdfhawk/interface/pages/FileViewers/pdf_reader_page.dart';
import 'package:pdfhawk/interface/painters/shape_painter.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:pdfhawk/logic/services/writer_recovery.dart';
import 'package:pdfhawk/logic/services/hawk_crypto_service.dart';
import 'package:pdfhawk/interface/globals/resize_drag_wrapper.dart';

class PdfWriterPage extends StatefulWidget {
  final List<WriterElement>? initialElements;
  final String? initialDeltaJson;
  final WriterArchive? archive;
  final String? recoveryId;

  const PdfWriterPage({
    super.key,
    this.initialElements,
    this.initialDeltaJson,
    this.archive,
    this.recoveryId,
  });

  @override
  State<PdfWriterPage> createState() => _PdfWriterPageState();
}

class _PdfWriterPageState extends State<PdfWriterPage>
    with WidgetsBindingObserver {
  late WriterDocumentModel _document;
  late QuillController _quillController;
  late FocusNode _editorFocusNode;
  Timer? _autoSaveTimer;
  String? _selectedElementId;
  bool _isSaving = false;
  bool _isAutoSaving = false;

  late final WriterRecovery _recovery;
  late final StreamSubscription _changes;
  int _revision = 0;

  final _paperScroll = ScrollController();
  final _paperKey = GlobalKey();
  WriterLayout get _layout => WriterLayout(_pageWidth, _pageHeight);

  double? _pageWidth;
  double? _pageHeight;
  double? _marginTop;
  double? _marginBottom;
  double? _marginLeft;
  double? _marginRight;
  Color? _pageColor;
  Color? _writingBgColor;

  void _checkAutoPageCreation() {}

  @override
  void initState() {
    super.initState();
    _recovery = WriterRecovery(widget.recoveryId);
    WidgetsBinding.instance.addObserver(this);
    Document quillDoc;
    List<WriterElement> restoredOverlays = [];
    final draft = widget.archive?.document;
    if (draft != null) {
      quillDoc = Document.fromDelta(
        Delta.fromJson(jsonDecode(draft.quillDeltaJson) as List),
      );
      restoredOverlays = draft.overlays;
      _pageWidth = draft.pageWidth;
      _pageHeight = draft.pageHeight;
      _marginTop = draft.marginTop;
      _marginBottom = draft.marginBottom;
      _marginLeft = draft.marginLeft;
      _marginRight = draft.marginRight;
      final color = int.tryParse(draft.pageColorHex ?? '', radix: 16);
      if (color != null) _pageColor = Color(color);
    } else if (widget.initialDeltaJson != null) {
      try {
        final decoded = jsonDecode(widget.initialDeltaJson!);
        if (decoded is Map<String, dynamic>) {
          final encodedDelta =
              decoded['deltaJson'] ?? decoded['quillDeltaJson'];
          quillDoc = Document.fromDelta(
            Delta.fromJson(jsonDecode(encodedDelta as String) as List),
          );

          _pageWidth = (decoded['pageWidth'] as num?)?.toDouble();
          _pageHeight = (decoded['pageHeight'] as num?)?.toDouble();
          _marginTop = (decoded['marginTop'] as num?)?.toDouble();
          _marginBottom = (decoded['marginBottom'] as num?)?.toDouble();
          _marginLeft = (decoded['marginLeft'] as num?)?.toDouble();
          _marginRight = (decoded['marginRight'] as num?)?.toDouble();
          if (decoded['pageColorHex'] != null) {
            try {
              final hexStr = decoded['pageColorHex'] as String;
              _pageColor = Color(int.parse(hexStr, radix: 16));
            } catch (_) {}
          }
        } else {
          quillDoc = Document.fromDelta(Delta.fromJson(decoded as List));
        }
      } catch (_) {
        quillDoc = Document();
      }
    } else if (widget.initialElements != null &&
        widget.initialElements!.isNotEmpty) {
      // Build a delta from text elements
      final delta = Delta();
      for (var el in widget.initialElements!) {
        if (el.type == ElementType.text) {
          delta.insert(el.textContent);
          delta.insert('\n');
        } else {
          restoredOverlays.add(el);
        }
      }
      quillDoc = delta.isNotEmpty ? Document.fromDelta(delta) : Document();
    } else {
      quillDoc = Document();
    }

    _editorFocusNode = FocusNode();

    _quillController = QuillController(
      document: quillDoc,
      selection: const TextSelection.collapsed(offset: 0),
    );

    // Initialize 12pt as default font size if document is new/empty
    if (quillDoc.isEmpty() || quillDoc.toPlainText().trim().isEmpty) {
      _quillController.formatSelection(Attribute.fromKeyValue('size', '12'));
    }

    String? initialPageHex;
    if (_pageColor != null) {
      initialPageHex = _pageColor!.toARGB32().toRadixString(16).padLeft(8, '0');
    }

    _document = WriterDocumentModel(
      quillDeltaJson: jsonEncode(_quillController.document.toDelta().toJson()),
      overlays: restoredOverlays,
      pageWidth: _pageWidth,
      pageHeight: _pageHeight,
      marginTop: _marginTop,
      marginBottom: _marginBottom,
      marginLeft: _marginLeft,
      marginRight: _marginRight,
      pageColorHex: initialPageHex,
    );

    _changes = _quillController.document.changes.listen((_) {
      _scheduleDebouncedAutoSave();
    });
    if (widget.initialDeltaJson != null) _scheduleDebouncedAutoSave();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused &&
        (_autoSaveTimer?.isActive ?? false)) {
      unawaited(_autoSave());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoSaveTimer?.cancel();
    _changes.cancel();
    final archive = widget.archive;
    if (archive != null) unawaited(_recovery.idle.then((_) => archive.close()));
    _paperScroll.dispose();
    _editorFocusNode.dispose();
    _quillController.dispose();
    super.dispose();
  }

  void _updateQuillJson() {
    String? pageHex;
    if (_pageColor != null) {
      pageHex = _pageColor!.toARGB32().toRadixString(16).padLeft(8, '0');
    }
    _document = WriterDocumentModel(
      quillDeltaJson: jsonEncode(_quillController.document.toDelta().toJson()),
      overlays: _document.overlays,
      pageWidth: _pageWidth,
      pageHeight: _pageHeight,
      marginTop: _marginTop,
      marginBottom: _marginBottom,
      marginLeft: _marginLeft,
      marginRight: _marginRight,
      pageColorHex: pageHex,
    );
  }

  void _scheduleDebouncedAutoSave() {
    _revision++;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 800), _autoSave);
  }

  Future<void> _autoSave() async {
    if (!mounted) return;
    _autoSaveTimer?.cancel();
    _updateQuillJson();
    final revision = ++_revision;
    setState(() => _isAutoSaving = true);
    try {
      await _recovery.write(_document.toJson());
    } catch (_) {
      if (mounted) {
        plainToast(
          msg: 'Recovery save failed. Save a .hawk copy before closing.',
        );
      }
    } finally {
      if (mounted && (revision == _revision || _isSaving)) {
        setState(() => _isAutoSaving = false);
      }
    }
  }

  Future<bool> _clearAutoSave() async {
    _autoSaveTimer?.cancel();
    try {
      await _recovery.clear();
      return true;
    } catch (_) {
      if (mounted) plainToast(msg: 'Could not remove the recovery draft.');
      return false;
    }
  }

  String _getSuggestedFileName({String fallback = "Document"}) {
    try {
      final plainText = _quillController.document.toPlainText().trim();
      if (plainText.isNotEmpty) {
        final lines = plainText
            .split(RegExp(r'[\r\n]+'))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();

        if (lines.isNotEmpty) {
          final firstLine = lines.first;
          final words = firstLine
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .toList();

          if (words.isNotEmpty) {
            final chosenWords = words.take(8).toList();
            final combined = chosenWords.join(' ');
            final sanitized = combined
                .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();

            if (sanitized.isNotEmpty) {
              return sanitized;
            }
          }
        }
      }
    } catch (e) {
      debugPrint("Error extracting suggested file name: $e");
    }
    return "${fallback}_${DateTime.now().millisecondsSinceEpoch}";
  }

  Future<bool> _saveAsHawkDocument(BuildContext context) async {
    _updateQuillJson();
    final suggestedName = _getSuggestedFileName();
    final textController = TextEditingController(text: suggestedName);

    final String? docName = await showDialog<String>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: allradius(16.r)),
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          title: Text(
            "Save a new document (.hawk)",
            style: GoogleFonts.outfit(
              fontWeight: FontWeight.bold,
              fontSize: 18.sp,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Choose a name. If it already exists, a number will be added.",
                style: GoogleFonts.instrumentSans(
                  fontSize: 13.sp,
                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
                ),
              ),
              Gap(12.h),
              TextField(
                controller: textController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: "Document Name",
                  suffixText: ".hawk",
                  border: OutlineInputBorder(borderRadius: allradius(10.r)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, null),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              onPressed: () {
                final input = textController.text.trim();
                Navigator.pop(context, input.isEmpty ? suggestedName : input);
              },
              child: const Text("Save .hawk"),
            ),
          ],
        );
      },
    );

    if (docName != null && docName.isNotEmpty && mounted) {
      _autoSaveTimer?.cancel();
      final savedRevision = _revision;
      setState(() => _isSaving = true);
      try {
        final file = await HawkCryptoService.saveHawkFile(
          docName,
          _document.toJson(),
        );
        if (_revision == savedRevision) await _clearAutoSave();
        plainToast(msg: "Document saved as '${p.basename(file.path)}'!");
        return true;
      } catch (e) {
        if (mounted) _scheduleDebouncedAutoSave();
        plainToast(
          msg:
              "Could not save this draft. Check its images and storage location.",
        );
        debugPrint(e.toString());
        return false;
      } finally {
        if (mounted) setState(() => _isSaving = false);
      }
    }
    return false;
  }

  Future<bool> onBack() async {
    if (_isSaving) return false;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: allradius(20.r)),
          backgroundColor: isDark ? const Color(0xFF1E1E24) : Colors.white,
          title: Row(
            children: [
              Container(
                padding: EdgeInsets.all(8.r),
                decoration: BoxDecoration(
                  color: Colors.amber.shade700.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.amber.shade700,
                  size: 22.sp,
                ),
              ),
              Gap(10.w),
              Expanded(
                child: Text(
                  "Leave Document?",
                  style: GoogleFonts.outfit(
                    fontWeight: FontWeight.bold,
                    fontSize: 17.sp,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            "Save an editable copy before closing? Discard removes only this recovery draft. Existing files are kept.",
            style: GoogleFonts.inter(
              fontSize: 12.5.sp,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
              height: 1.4,
            ),
          ),
          actionsPadding: EdgeInsets.symmetric(
            horizontal: 16.w,
            vertical: 12.h,
          ),
          actions: [
            // 1. Continue Editing (Cancel dialog)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'cancel'),
              child: Text(
                "Continue",
                style: TextStyle(
                  fontSize: 12.sp,
                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                ),
              ),
            ),
            // 2. Discard / Delete
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(dialogContext, 'delete'),
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 14.sp,
                color: Colors.redAccent,
              ),
              label: Text(
                "Discard",
                style: TextStyle(fontSize: 12.sp, color: Colors.redAccent),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.redAccent, width: 1),
                shape: RoundedRectangleBorder(borderRadius: allradius(10.r)),
              ),
            ),
            // 3. Save Document
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(dialogContext, 'save'),
              icon: Icon(Icons.save_rounded, size: 14.sp, color: Colors.white),
              label: Text(
                "Save",
                style: TextStyle(
                  fontSize: 12.sp,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                shape: RoundedRectangleBorder(borderRadius: allradius(10.r)),
              ),
            ),
          ],
        );
      },
    );

    if (action == 'save') {
      if (!mounted) return false;
      final saved = await _saveAsHawkDocument(context);
      if (saved && mounted) {
        Navigator.pop(context);
        return true;
      }
      return false;
    } else if (action == 'delete') {
      if (!await _clearAutoSave()) return false;
      Fluttertoast.showToast(
        msg: "Document changes discarded.",
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.BOTTOM,
        backgroundColor: Colors.grey.shade800,
        textColor: Colors.white,
      );
      if (mounted) {
        Navigator.pop(context);
      }
      return true;
    }

    // Cancel or dismissed -> stay in editor
    return false;
  }

  // --- ACTIONS ---

  void _addElement(ElementType type) async {
    final id = "el_${type.name}_${DateTime.now().millisecondsSinceEpoch}";
    WriterElement newElement;

    if (type == ElementType.image) {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result == null || result.files.single.path == null) return;
      newElement = WriterElement(
        id: id,
        type: type,
        imagePath: result.files.single.path,
        width: 150,
        height: 150,
        x: 40,
        y: 80,
        isOverlay: true,
      );
    } else {
      // Shape
      newElement = WriterElement(
        id: id,
        type: type,
        shapeType: ShapeType.rectangle,
        fillColorValue: Colors.teal.shade100.withValues(alpha: 0.4).toARGB32(),
        borderColorValue: Colors.teal.toARGB32(),
        borderWidth: 2.0,
        width: 120,
        height: 80,
        x: 40,
        y: 80,
        isOverlay: true,
      );
    }

    if (!mounted) return;
    final width = _paperKey.currentContext?.size?.width;
    if (_paperScroll.hasClients && width != null && width > 0) {
      newElement.y += _paperScroll.offset * _layout.width / width;
    }
    final frame = _layout.bounds(newElement);
    newElement = newElement.copyWith(
      x: frame.left,
      y: frame.top,
      width: frame.width,
      height: frame.height,
    );
    setState(() {
      _document.overlays.add(newElement);
      _selectedElementId = id;
    });
    _autoSave();
  }

  void _addInlineElement(ElementType type) async {
    final index = _quillController.selection.baseOffset;
    if (type == ElementType.image) {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result == null || result.files.single.path == null) return;
      final imagePath = result.files.single.path!;

      _quillController.replaceText(index, 0, BlockEmbed.image(imagePath), null);
      _quillController.moveCursorToPosition(index + 1);
    } else {
      if (!mounted) return;
      final selectedShape = await showDialog<ShapeType>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text("Select Shape Type"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.crop_square_rounded),
                  title: const Text("Rectangle"),
                  onTap: () => Navigator.pop(context, ShapeType.rectangle),
                ),
                ListTile(
                  leading: const Icon(Icons.circle_outlined),
                  title: const Text("Circle"),
                  onTap: () => Navigator.pop(context, ShapeType.circle),
                ),
                ListTile(
                  leading: const Icon(Icons.lens_outlined),
                  title: const Text("Oval"),
                  onTap: () => Navigator.pop(context, ShapeType.oval),
                ),
              ],
            ),
          );
        },
      );
      if (selectedShape == null) return;

      final shapeData = jsonEncode({
        'shapeType': selectedShape.name,
        'fillColor': Colors.teal.shade100.withValues(alpha: 0.4).toARGB32(),
        'borderColor': Colors.teal.toARGB32(),
        'borderWidth': 2.0,
        'width': 120.0,
        'height': 80.0,
      });

      _quillController.replaceText(
        index,
        0,
        BlockEmbed('shape', shapeData),
        null,
      );
      _quillController.moveCursorToPosition(index + 1);
    }
  }

  void _deleteElement(String id) {
    setState(() {
      _document.overlays.removeWhere((e) => e.id == id);
      if (_selectedElementId == id) {
        _selectedElementId = null;
      }
    });
    _autoSave();
  }

  void _updateElement(WriterElement el) {
    setState(() {
      final idx = _document.overlays.indexWhere((e) => e.id == el.id);
      if (idx != -1) {
        _document.overlays[idx] = el;
      }
    });
    _scheduleDebouncedAutoSave();
  }

  // --- COMPILATION & SAVE ---

  Future<void> _exportToPdf() async {
    _updateQuillJson();
    setState(() {
      _isSaving = true;
    });

    try {
      final suggestedName = _getSuggestedFileName(fallback: "WriterExport");
      final outputFile = await StorageService.saveExportedFile(
        fileName: "$suggestedName.pdf",
        bytes: await WriterPdfExport.compile(_document),
      );

      // PDF export never consumes the editable source or its recovery record.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Exported PDF: ${outputFile.path.split('/').last}"),
            action: SnackBarAction(
              label: "Open",
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => PDFReaderPage(pdfFile: outputFile),
                  ),
                );
              },
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("PDF Export Failed: $e"),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  void _showImageLongPressPrompt(WriterElement el) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(20.r),
              topRight: Radius.circular(20.r),
            ),
          ),
          padding: EdgeInsets.symmetric(vertical: 20.h, horizontal: 24.w),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "Image Options",
                style: GoogleFonts.outfit(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              Gap(16.h),
              ListTile(
                leading: const Icon(Icons.edit_rounded, color: Colors.blue),
                title: const Text("Edit Image Layout (Crop, Rotation, Size)"),
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    _selectedElementId = el.id;
                  });
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.swap_horiz_rounded,
                  color: Colors.teal,
                ),
                title: const Text("Replace Image File"),
                onTap: () async {
                  Navigator.pop(context);
                  final result = await FilePicker.platform.pickFiles(
                    type: FileType.image,
                  );
                  if (result != null && result.files.single.path != null) {
                    _updateElement(
                      el.copyWith(imagePath: result.files.single.path),
                    );
                  }
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_forever_rounded,
                  color: Colors.red,
                ),
                title: const Text("Delete Image"),
                onTap: () {
                  Navigator.pop(context);
                  _deleteElement(el.id);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  // --- ADD OVERLAY MODAL MENU ---

  void _showAddOverlayMenu(BuildContext context, ThemeData theme, bool isDark) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 10,
                offset: Offset(0, -2),
              ),
            ],
          ),
          padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 24.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Add Elements",
                style: GoogleFonts.outfit(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              Gap(4.h),
              Text(
                "Insert elements flowing inline with your text, or float them as absolute draggable overlays.",
                style: GoogleFonts.instrumentSans(
                  fontSize: 12.sp,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
              Gap(24.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildOverlayOptionCard(
                    icon: Icons.image_outlined,
                    label: "Inline Image",
                    description: "Flows with text",
                    color: Colors.teal.shade500,
                    isDark: isDark,
                    onTap: () {
                      Navigator.pop(context);
                      _addInlineElement(ElementType.image);
                    },
                  ),
                  _buildOverlayOptionCard(
                    icon: Icons.image_rounded,
                    label: "Overlay Image",
                    description: "Draggable layer",
                    color: Colors.teal.shade700,
                    isDark: isDark,
                    onTap: () {
                      Navigator.pop(context);
                      _addElement(ElementType.image);
                    },
                  ),
                ],
              ),
              Gap(16.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildOverlayOptionCard(
                    icon: Icons.category_outlined,
                    label: "Inline Shape",
                    description: "Flows with text",
                    color: Colors.orange.shade500,
                    isDark: isDark,
                    onTap: () {
                      Navigator.pop(context);
                      _addInlineElement(ElementType.shape);
                    },
                  ),
                  _buildOverlayOptionCard(
                    icon: Icons.category_rounded,
                    label: "Overlay Shape",
                    description: "Draggable layer",
                    color: Colors.orange.shade700,
                    isDark: isDark,
                    onTap: () {
                      Navigator.pop(context);
                      _addElement(ElementType.shape);
                    },
                  ),
                ],
              ),
              Gap(16.h),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOverlayOptionCard({
    required IconData icon,
    required String label,
    required String description,
    required Color color,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 140.w,
        padding: EdgeInsets.symmetric(vertical: 16.h, horizontal: 12.w),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2C2C2E) : Colors.grey.shade50,
          borderRadius: allradius(16.r),
          border: Border.all(
            color: isDark ? Colors.white10 : Colors.grey.shade200,
          ),
        ),
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.all(12.r),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 28.r),
            ),
            Gap(12.h),
            Text(
              label,
              style: GoogleFonts.outfit(
                fontSize: 14.sp,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            Gap(4.h),
            Text(
              description,
              textAlign: TextAlign.center,
              style: GoogleFonts.instrumentSans(
                fontSize: 10.sp,
                color: isDark ? Colors.white38 : Colors.black38,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- SUB-WIDGET BUILDERS ---

  Widget _buildElementOnCanvas(WriterElement el, double scale) {
    if (el.type == ElementType.image && el.imagePath != null) {
      final file = File(el.imagePath!);
      if (!file.existsSync()) {
        return const Center(child: Icon(Icons.broken_image_rounded, size: 40));
      }
      return LayoutBuilder(
        builder: (context, constraints) {
          final rect = WriterLayout.imageRect(
            el,
            constraints.maxWidth,
            constraints.maxHeight,
          );
          return Transform.rotate(
            angle: el.rotation * 3.141592653589793 / 180,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fromRect(
                  rect: rect,
                  child: Image.file(file, fit: BoxFit.cover),
                ),
              ],
            ),
          );
        },
      );
    } else if (el.type == ElementType.shape && el.shapeType != null) {
      final fillColor = el.fillColorValue != null
          ? Color(el.fillColorValue!)
          : Colors.transparent;
      final borderColor = el.borderColorValue != null
          ? Color(el.borderColorValue!)
          : Colors.black;

      return CustomPaint(
        painter: ShapePainter(
          shapeType: el.shapeType!,
          fillColor: fillColor,
          isFilled: fillColor.a > 0,
          borderColor: borderColor,
          borderWidth: el.borderWidth * scale,
        ),
        size: Size(el.width, el.height),
      );
    }

    return const SizedBox();
  }

  void _showMoreOptionsBottomSheet(
    BuildContext pageContext,
    ThemeData theme,
    bool isDark,
  ) {
    MarginUnit selectedUnit = MarginUnit.inch;

    showModalBottomSheet(
      context: pageContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetContext) {
        return StatefulBuilder(
          builder: (context, setBottomSheetState) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 16,
                    offset: Offset(0, -4),
                  ),
                ],
              ),
              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          "Document Options & Layout",
                          style: GoogleFonts.outfit(
                            fontSize: 18.sp,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    Gap(12.h),

                    // Section 1: Save & Export Actions
                    Text(
                      "Save & Export",
                      style: GoogleFonts.inter(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    Gap(10.h),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: (_isSaving || _isAutoSaving)
                                ? null
                                : () {
                                    Navigator.pop(context);
                                    _saveAsHawkDocument(pageContext);
                                  },
                            icon: Icon(
                              Icons.lock_outline_rounded,
                              size: 16.sp,
                              color: theme.colorScheme.primary,
                            ),
                            label: Text(
                              "Save .hawk",
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 12.sp,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.symmetric(vertical: 12.h),
                              side: BorderSide(
                                color: theme.colorScheme.primary,
                                width: 1.2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: allradius(12.r),
                              ),
                            ),
                          ),
                        ),
                        Gap(12.w),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: (_isSaving || _isAutoSaving)
                                ? null
                                : () {
                                    Navigator.pop(context);
                                    _exportToPdf();
                                  },
                            icon: _isSaving
                                ? SizedBox(
                                    width: 14.r,
                                    height: 14.r,
                                    child: const CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    Icons.picture_as_pdf_outlined,
                                    size: 16.sp,
                                    color: Colors.white,
                                  ),
                            label: Text(
                              "Save PDF",
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 12.sp,
                                color: Colors.white,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: theme.colorScheme.primary,
                              padding: EdgeInsets.symmetric(vertical: 12.h),
                              shape: RoundedRectangleBorder(
                                borderRadius: allradius(12.r),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Gap(24.h),
                    const Divider(),
                    Gap(12.h),

                    // Section 2: Page Margins & Layout Configurations
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          "Page Layout & Margins",
                          style: GoogleFonts.inter(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        // Unit Segmented Selector (in / cm / pt)
                        SegmentedButton<MarginUnit>(
                          style: SegmentedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.symmetric(horizontal: 4.w),
                            textStyle: TextStyle(
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: MarginUnit.inch,
                              label: Text("in"),
                            ),
                            ButtonSegment(
                              value: MarginUnit.cm,
                              label: Text("cm"),
                            ),
                            ButtonSegment(
                              value: MarginUnit.pt,
                              label: Text("pt"),
                            ),
                          ],
                          selected: {selectedUnit},
                          onSelectionChanged: (newVal) {
                            setBottomSheetState(() {
                              selectedUnit = newVal.first;
                            });
                          },
                        ),
                      ],
                    ),
                    Gap(12.h),

                    // Main Row: Thumbnail with live margin marking on Left, 2x2 Grid of Margin Adjusters on Right (MainAxisAlignment.spaceBetween)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // 1. Interactive Page Thumbnail with live margin markings
                        _buildMarginThumbnail(
                          top: _marginTop ?? 36.0,
                          bottom: _marginBottom ?? 36.0,
                          left: _marginLeft ?? 36.0,
                          right: _marginRight ?? 36.0,
                          isDark: isDark,
                          theme: theme,
                        ),

                        // 2. 2x2 Grid of Margin Adjusters (Top, Bottom, Left, Right)
                        SizedBox(
                          width: 215.w,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Top Row: Top & Bottom
                              Row(
                                children: [
                                  Expanded(
                                    child: MarginBoxAdjuster(
                                      label: "Top",
                                      icon: Icons.vertical_align_top_rounded,
                                      valuePt: _marginTop ?? 36.0,
                                      unit: selectedUnit,
                                      isDark: isDark,
                                      theme: theme,
                                      onPtChanged: (val) {
                                        setState(() => _marginTop = val);
                                        setBottomSheetState(() {});
                                        _checkAutoPageCreation();
                                        _scheduleDebouncedAutoSave();
                                      },
                                    ),
                                  ),
                                  Gap(8.w),
                                  Expanded(
                                    child: MarginBoxAdjuster(
                                      label: "Bottom",
                                      icon: Icons.vertical_align_bottom_rounded,
                                      valuePt: _marginBottom ?? 36.0,
                                      unit: selectedUnit,
                                      isDark: isDark,
                                      theme: theme,
                                      onPtChanged: (val) {
                                        setState(() => _marginBottom = val);
                                        setBottomSheetState(() {});
                                        _checkAutoPageCreation();
                                        _scheduleDebouncedAutoSave();
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              Gap(8.h),
                              // Bottom Row: Left & Right
                              Row(
                                children: [
                                  Expanded(
                                    child: MarginBoxAdjuster(
                                      label: "Left",
                                      icon: Icons.align_horizontal_left_rounded,
                                      valuePt: _marginLeft ?? 36.0,
                                      unit: selectedUnit,
                                      isDark: isDark,
                                      theme: theme,
                                      onPtChanged: (val) {
                                        setState(() => _marginLeft = val);
                                        setBottomSheetState(() {});
                                        _checkAutoPageCreation();
                                        _scheduleDebouncedAutoSave();
                                      },
                                    ),
                                  ),
                                  Gap(8.w),
                                  Expanded(
                                    child: MarginBoxAdjuster(
                                      label: "Right",
                                      icon:
                                          Icons.align_horizontal_right_rounded,
                                      valuePt: _marginRight ?? 36.0,
                                      unit: selectedUnit,
                                      isDark: isDark,
                                      theme: theme,
                                      onPtChanged: (val) {
                                        setState(() => _marginRight = val);
                                        setBottomSheetState(() {});
                                        _checkAutoPageCreation();
                                        _scheduleDebouncedAutoSave();
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Gap(10.h),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _marginTop = 36.0;
                              _marginBottom = 36.0;
                              _marginLeft = 36.0;
                              _marginRight = 36.0;
                            });
                            setBottomSheetState(() {});
                            _checkAutoPageCreation();
                            _scheduleDebouncedAutoSave();
                          },
                          icon: Icon(Icons.restart_alt_rounded, size: 14.sp),
                          label: Text(
                            "Reset (0.5 in)",
                            style: TextStyle(fontSize: 11.sp),
                          ),
                        ),
                      ],
                    ),
                    Gap(12.h),
                    Divider(
                      color: isDark ? Colors.white12 : Colors.grey.shade200,
                    ),
                    Gap(12.h),

                    // Section 3: Page Color (Final Export/Print Color)
                    Row(
                      children: [
                        Icon(
                          Icons.palette_outlined,
                          size: 16.sp,
                          color: theme.colorScheme.primary,
                        ),
                        Gap(6.w),
                        Text(
                          "Page Color (Print & Export)",
                          style: GoogleFonts.inter(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                    Gap(4.h),
                    Text(
                      "The actual background color of the exported PDF document.",
                      style: GoogleFonts.inter(
                        fontSize: 11.sp,
                        color: isDark
                            ? Colors.grey.shade400
                            : Colors.grey.shade600,
                      ),
                    ),
                    Gap(10.h),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildColorSwatch(
                            label: "White",
                            color: Colors.white,
                            isSelected:
                                _pageColor == null ||
                                _pageColor == Colors.white,
                            isDark: isDark,
                            onTap: () {
                              setState(() => _pageColor = Colors.white);
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                          _buildColorSwatch(
                            label: "Cream",
                            color: const Color(0xFFFAF8F5),
                            isSelected: _pageColor?.toARGB32() == 0xFFFAF8F5,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _pageColor = const Color(0xFFFAF8F5),
                              );
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                          _buildColorSwatch(
                            label: "Ivory",
                            color: const Color(0xFFFBF7EE),
                            isSelected: _pageColor?.toARGB32() == 0xFFFBF7EE,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _pageColor = const Color(0xFFFBF7EE),
                              );
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                          _buildColorSwatch(
                            label: "Mint",
                            color: const Color(0xFFF0FDF4),
                            isSelected: _pageColor?.toARGB32() == 0xFFF0FDF4,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _pageColor = const Color(0xFFF0FDF4),
                              );
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                          _buildColorSwatch(
                            label: "Ice Blue",
                            color: const Color(0xFFF0F9FF),
                            isSelected: _pageColor?.toARGB32() == 0xFFF0F9FF,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _pageColor = const Color(0xFFF0F9FF),
                              );
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                          _buildColorSwatch(
                            label: "Lavender",
                            color: const Color(0xFFFAF5FF),
                            isSelected: _pageColor?.toARGB32() == 0xFFFAF5FF,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _pageColor = const Color(0xFFFAF5FF),
                              );
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                          _buildColorSwatch(
                            label: "Peach",
                            color: const Color(0xFFFFF7ED),
                            isSelected: _pageColor?.toARGB32() == 0xFFFFF7ED,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _pageColor = const Color(0xFFFFF7ED),
                              );
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                          _buildColorSwatch(
                            label: "Slate",
                            color: const Color(0xFF1E293B),
                            isSelected: _pageColor?.toARGB32() == 0xFF1E293B,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _pageColor = const Color(0xFF1E293B),
                              );
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                          _buildColorSwatch(
                            label: "Midnight",
                            color: const Color(0xFF0F172A),
                            isSelected: _pageColor?.toARGB32() == 0xFF0F172A,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _pageColor = const Color(0xFF0F172A),
                              );
                              setBottomSheetState(() {});
                              _updateQuillJson();
                              _scheduleDebouncedAutoSave();
                            },
                          ),
                        ],
                      ),
                    ),
                    Gap(16.h),

                    // Section 4: Writing / Reading Comfort Background (View Only)
                    Row(
                      children: [
                        Icon(
                          Icons.visibility_outlined,
                          size: 16.sp,
                          color: theme.colorScheme.primary,
                        ),
                        Gap(6.w),
                        Text(
                          "Writing Background (View Only)",
                          style: GoogleFonts.inter(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                    Gap(4.h),
                    Text(
                      "Comfort view for writing without altering font colors or the exported PDF page color.",
                      style: GoogleFonts.inter(
                        fontSize: 11.sp,
                        color: isDark
                            ? Colors.grey.shade400
                            : Colors.grey.shade600,
                      ),
                    ),
                    Gap(10.h),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildColorSwatch(
                            label: "Auto (Page)",
                            color: _pageColor ?? Colors.white,
                            isSelected: _writingBgColor == null,
                            isDark: isDark,
                            onTap: () {
                              setState(() => _writingBgColor = null);
                              setBottomSheetState(() {});
                            },
                          ),
                          _buildColorSwatch(
                            label: "Paper",
                            color: Colors.white,
                            isSelected: _writingBgColor == Colors.white,
                            isDark: isDark,
                            onTap: () {
                              setState(() => _writingBgColor = Colors.white);
                              setBottomSheetState(() {});
                            },
                          ),
                          _buildColorSwatch(
                            label: "Sepia",
                            color: const Color(0xFFF4ECD8),
                            isSelected:
                                _writingBgColor?.toARGB32() == 0xFFF4ECD8,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _writingBgColor = const Color(0xFFF4ECD8),
                              );
                              setBottomSheetState(() {});
                            },
                          ),
                          _buildColorSwatch(
                            label: "Eye-Care",
                            color: const Color(0xFFEAF5EA),
                            isSelected:
                                _writingBgColor?.toARGB32() == 0xFFEAF5EA,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _writingBgColor = const Color(0xFFEAF5EA),
                              );
                              setBottomSheetState(() {});
                            },
                          ),
                          _buildColorSwatch(
                            label: "Charcoal",
                            color: const Color(0xFF222226),
                            isSelected:
                                _writingBgColor?.toARGB32() == 0xFF222226,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _writingBgColor = const Color(0xFF222226),
                              );
                              setBottomSheetState(() {});
                            },
                          ),
                          _buildColorSwatch(
                            label: "Slate Dark",
                            color: const Color(0xFF1E293B),
                            isSelected:
                                _writingBgColor?.toARGB32() == 0xFF1E293B,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _writingBgColor = const Color(0xFF1E293B),
                              );
                              setBottomSheetState(() {});
                            },
                          ),
                          _buildColorSwatch(
                            label: "OLED Black",
                            color: const Color(0xFF000000),
                            isSelected:
                                _writingBgColor?.toARGB32() == 0xFF000000,
                            isDark: isDark,
                            onTap: () {
                              setState(
                                () => _writingBgColor = const Color(0xFF000000),
                              );
                              setBottomSheetState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                    Gap(20.h),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildColorSwatch({
    required String label,
    required Color color,
    required bool isSelected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final isLightColor = color.computeLuminance() > 0.5;
    return Padding(
      padding: EdgeInsets.only(right: 12.w),
      child: InkWell(
        onTap: onTap,
        borderRadius: allradius(12.r),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38.r,
              height: 38.r,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF6366F1)
                      : (isDark ? Colors.white24 : Colors.black12),
                  width: isSelected ? 2.5 : 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: isSelected
                  ? Center(
                      child: Icon(
                        Icons.check_rounded,
                        size: 18.sp,
                        color: isLightColor ? Colors.black87 : Colors.white,
                      ),
                    )
                  : null,
            ),
            Gap(4.h),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 10.sp,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMarginThumbnail({
    required double top,
    required double bottom,
    required double left,
    required double right,
    required bool isDark,
    required ThemeData theme,
  }) {
    const double thumbWidth = 92.0;
    const double thumbHeight = 130.0;
    final double docW = _pageWidth ?? 595.28;
    final double docH = _pageHeight ?? 841.89;

    final double sX = thumbWidth / docW;
    final double sY = thumbHeight / docH;

    final double t = (top * sY).clamp(4.0, thumbHeight * 0.38);
    final double b = (bottom * sY).clamp(4.0, thumbHeight * 0.38);
    final double l = (left * sX).clamp(4.0, thumbWidth * 0.38);
    final double r = (right * sX).clamp(4.0, thumbWidth * 0.38);

    final double printableW = (thumbWidth - l - r).clamp(12.0, thumbWidth);
    final double printableH = (thumbHeight - t - b).clamp(12.0, thumbHeight);

    return Container(
      width: thumbWidth,
      height: thumbHeight,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF28282B) : Colors.white,
        borderRadius: allradius(8.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.15),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: isDark ? Colors.white24 : Colors.grey.shade300,
          width: 1.2,
        ),
      ),
      child: Stack(
        children: [
          // Shaded margin outer regions
          Positioned.fill(
            child: Container(
              color: theme.colorScheme.primary.withValues(alpha: 0.05),
            ),
          ),

          // Printable area interior
          Positioned(
            left: l,
            top: t,
            width: printableW,
            height: printableH,
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E1E20) : Colors.white,
                borderRadius: allradius(3.r),
                border: Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.4),
                  width: 1,
                ),
              ),
              padding: EdgeInsets.all(3.r),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Container(
                    height: 2.5.h,
                    width: printableW * 0.6,
                    color: theme.colorScheme.primary.withValues(alpha: 0.4),
                  ),
                  Container(
                    height: 2.h,
                    width: printableW * 0.85,
                    color: isDark ? Colors.white24 : Colors.grey.shade300,
                  ),
                  Container(
                    height: 2.h,
                    width: printableW * 0.7,
                    color: isDark ? Colors.white24 : Colors.grey.shade300,
                  ),
                ],
              ),
            ),
          ),

          // L-shaped Corner crop marks on thumbnail
          Positioned(
            left: l,
            top: t,
            width: printableW,
            height: printableH,
            child: IgnorePointer(
              child: CustomPaint(
                painter: MarginGuidePainter(
                  isDark: isDark,
                  guideColor: theme.colorScheme.primary.withValues(alpha: 0.7),
                ),
              ),
            ),
          ),

          // Mini dimension badges
          Positioned(
            top: 2,
            left: 0,
            right: 0,
            child: Center(
              child: Text(
                "${top.toInt()}pt",
                style: TextStyle(
                  fontSize: 7.sp,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 2,
            left: 0,
            right: 0,
            child: Center(
              child: Text(
                "${bottom.toInt()}pt",
                style: TextStyle(
                  fontSize: 7.sp,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaper(bool isPaperDark) {
    final theme = Theme.of(context);
    final defaultTextColor = isPaperDark
        ? const Color(0xFFF9FAFB)
        : const Color(0xFF111827);
    final secondaryTextColor = isPaperDark
        ? Colors.grey.shade400
        : Colors.grey.shade600;

    final overlays = _document.overlays;
    return LayoutBuilder(
      builder: (context, box) {
        final layout = _layout;
        final scale = box.maxWidth / layout.width;
        var sheets = 1;
        for (final element in overlays) {
          final page = layout.pageOf(element.y);
          if (page >= sheets) sheets = page + 1;
        }
        // The text and the overlays share one scroll origin.
        return SingleChildScrollView(
          controller: _paperScroll,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: sheets * layout.height * scale,
            ),
            child: Stack(
              key: _paperKey,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: QuillEditor.basic(
                    controller: _quillController,
                    focusNode: _editorFocusNode,
                    config: QuillEditorConfig(
                      padding: EdgeInsets.fromLTRB(
                        (_marginLeft ?? 36) * scale,
                        (_marginTop ?? 36) * scale,
                        (_marginRight ?? 36) * scale,
                        (_marginBottom ?? 36) * scale,
                      ),
                      autoFocus: true,
                      expands: false,
                      scrollable: false,
                      customStyles: DefaultStyles(
                        paragraph: DefaultTextBlockStyle(
                          GoogleFonts.inter(
                            fontSize: 13.sp,
                            color: defaultTextColor,
                            height: 1.5,
                          ),
                          const HorizontalSpacing(0, 0),
                          const VerticalSpacing(0, 0),
                          const VerticalSpacing(0, 0),
                          null,
                        ),
                        h1: DefaultTextBlockStyle(
                          GoogleFonts.outfit(
                            fontSize: 24.sp,
                            fontWeight: FontWeight.bold,
                            color: defaultTextColor,
                            height: 1.3,
                          ),
                          const HorizontalSpacing(0, 0),
                          const VerticalSpacing(8, 4),
                          const VerticalSpacing(0, 0),
                          null,
                        ),
                        h2: DefaultTextBlockStyle(
                          GoogleFonts.outfit(
                            fontSize: 20.sp,
                            fontWeight: FontWeight.bold,
                            color: defaultTextColor,
                            height: 1.3,
                          ),
                          const HorizontalSpacing(0, 0),
                          const VerticalSpacing(6, 3),
                          const VerticalSpacing(0, 0),
                          null,
                        ),
                        h3: DefaultTextBlockStyle(
                          GoogleFonts.outfit(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w600,
                            color: defaultTextColor,
                            height: 1.3,
                          ),
                          const HorizontalSpacing(0, 0),
                          const VerticalSpacing(4, 2),
                          const VerticalSpacing(0, 0),
                          null,
                        ),
                        lists: DefaultListBlockStyle(
                          GoogleFonts.inter(
                            fontSize: 13.sp,
                            color: defaultTextColor,
                            height: 1.5,
                          ),
                          const HorizontalSpacing(0, 0),
                          const VerticalSpacing(2, 2),
                          const VerticalSpacing(0, 0),
                          null,
                          null,
                        ),
                        quote: DefaultTextBlockStyle(
                          GoogleFonts.inter(
                            fontSize: 13.sp,
                            fontStyle: FontStyle.italic,
                            color: secondaryTextColor,
                            height: 1.5,
                          ),
                          const HorizontalSpacing(12, 12),
                          const VerticalSpacing(6, 6),
                          const VerticalSpacing(0, 0),
                          BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: theme.colorScheme.primary,
                                width: 3.w,
                              ),
                            ),
                          ),
                        ),
                        code: DefaultTextBlockStyle(
                          GoogleFonts.jetBrainsMono(
                            fontSize: 12.sp,
                            color: defaultTextColor,
                          ),
                          const HorizontalSpacing(6, 6),
                          const VerticalSpacing(4, 4),
                          const VerticalSpacing(0, 0),
                          BoxDecoration(
                            color: isPaperDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.black.withValues(alpha: 0.05),
                            borderRadius: allradius(4.r),
                          ),
                        ),
                      ),
                      embedBuilders: [
                        LocalImageEmbedBuilder(),
                        ShapeEmbedBuilder(),
                      ],
                    ),
                  ),
                ),

                // 2. Positioned Layout for Overlays (Images / Shapes)
                ...overlays.map((el) {
                  final isSel = el.id == _selectedElementId;
                  final frame = layout.bounds(el);
                  return ResizeDragWrapper(
                    key: ValueKey(el.id),
                    x: frame.left * scale,
                    y: frame.top * scale,
                    width: frame.width * scale,
                    height: frame.height * scale,
                    isSelected: isSel,
                    onTap: () {
                      setState(() {
                        _selectedElementId = el.id;
                      });
                    },
                    onDoubleTap: () {},
                    onLongPress: () {
                      if (el.type == ElementType.image) {
                        _showImageLongPressPrompt(el);
                      } else {
                        setState(() {
                          _selectedElementId = el.id;
                        });
                      }
                    },
                    onRectChanged: (newRect) {
                      final next = layout.fit(
                        Rect.fromLTWH(
                          newRect.left / scale,
                          newRect.top / scale,
                          newRect.width / scale,
                          newRect.height / scale,
                        ),
                      );
                      _updateElement(
                        el.copyWith(
                          x: next.left,
                          y: next.top,
                          width: next.width,
                          height: next.height,
                        ),
                      );
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _buildElementOnCanvas(el, scale),
                        if (isSel)
                          Positioned(
                            top: 2,
                            right: 2,
                            child: Container(
                              padding: EdgeInsets.all(2.r),
                              decoration: const BoxDecoration(
                                color: Colors.redAccent,
                                shape: BoxShape.circle,
                              ),
                              child: GestureDetector(
                                onTap: () => _deleteElement(el.id),
                                child: Icon(
                                  Icons.close,
                                  size: 12.sp,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final overlays = _document.overlays;

    final effectivePaperColor = _writingBgColor ?? _pageColor ?? Colors.white;
    final isPaperDark = effectivePaperColor.computeLuminance() < 0.5;
    // Selected element
    WriterElement? selectedEl;
    if (_selectedElementId != null) {
      try {
        selectedEl = overlays.firstWhere((e) => e.id == _selectedElementId);
      } catch (_) {}
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await onBack();
      },
      child: Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF121212)
            : Colors.grey.shade100,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                borderRadius: allradius(999.r),
                onTap: () => onBack(),
                child: Padding(
                  padding: EdgeInsets.all(6.r),
                  child: Icon(Icons.arrow_back_ios_new_rounded, size: 18.sp),
                ),
              ),
              if (_isAutoSaving)
                Padding(
                  padding: EdgeInsets.only(right: 4.w),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 14.r,
                        height: 14.r,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.r,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      Gap(6.w),
                      Text(
                        "Autosaving...",
                        style: GoogleFonts.inter(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w500,
                          color: isDark
                              ? Colors.grey.shade400
                              : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              InkWell(
                borderRadius: allradius(999.r),
                onTap: () =>
                    _showMoreOptionsBottomSheet(context, theme, isDark),
                child: Padding(
                  padding: EdgeInsets.all(6.r),
                  child: Icon(Icons.more_vert_rounded, size: 18.sp),
                ),
              ),
            ],
          ),
        ),
        body: _isSaving
            ? const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(),
                    Gap(16),
                    Text("Compiling and saving your document..."),
                  ],
                ),
              )
            : Column(
                children: [
                  // Floating command row formatting toolbar
                  Container(
                    margin: EdgeInsets.symmetric(
                      horizontal: 12.w,
                      vertical: 8.h,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                      borderRadius: allradius(12.r),
                      border: Border.all(
                        color: isDark ? Colors.white10 : Colors.grey.shade200,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.35 : 0.08,
                          ),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4.w),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.add),
                                tooltip: "Add Element (Insert)",
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    _showAddOverlayMenu(context, theme, isDark),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 24.h,
                          color: isDark ? Colors.white12 : Colors.grey.shade300,
                          margin: EdgeInsets.symmetric(horizontal: 4.w),
                        ),
                        Expanded(
                          child: QuillSimpleToolbar(
                            controller: _quillController,
                            config: QuillSimpleToolbarConfig(
                              multiRowsDisplay: false,
                              showFontFamily: true,
                              showFontSize: true,
                              buttonOptions: QuillSimpleToolbarButtonOptions(
                                fontSize: QuillToolbarFontSizeButtonOptions(
                                  items: const {
                                    '8 pt': '8',
                                    '9 pt': '9',
                                    '10 pt': '10',
                                    '11 pt': '11',
                                    '12 pt': '12',
                                    '14 pt': '14',
                                    '16 pt': '16',
                                    '18 pt': '18',
                                    '20 pt': '20',
                                    '24 pt': '24',
                                    '28 pt': '28',
                                    '32 pt': '32',
                                    '36 pt': '36',
                                    '48 pt': '48',
                                    '72 pt': '72',
                                    'Clear Size': '0',
                                  },
                                ),
                              ),
                              showBoldButton: true,
                              showItalicButton: true,
                              showUnderLineButton: true,
                              showStrikeThrough: true,
                              showColorButton: true,
                              showBackgroundColorButton: true,
                              showLink: true,
                              showAlignmentButtons: true,
                              showListNumbers: true,
                              showListBullets: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Single unified whiteboard canvas (Google Docs & Notes app style)
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF141416)
                            : Colors.grey.shade200,
                      ),
                      child: Center(
                        child: Container(
                          constraints: BoxConstraints(maxWidth: 720.w),
                          margin: EdgeInsets.symmetric(
                            vertical: 12.h,
                            horizontal: 12.w,
                          ),
                          decoration: BoxDecoration(
                            color: effectivePaperColor,
                            borderRadius: allradius(12.r),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : Colors.black.withValues(alpha: 0.08),
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.45 : 0.08,
                                ),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: allradius(12.r),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                if (_selectedElementId != null) {
                                  setState(() {
                                    _selectedElementId = null;
                                  });
                                }
                                if (!_editorFocusNode.hasFocus) {
                                  _editorFocusNode.requestFocus();
                                }
                              },
                              child: _buildPaper(isPaperDark),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Slide-in glassmorphic settings inspector panel
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (child, animation) {
                      final curvedAnimation = CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOut,
                      );
                      return SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.2),
                          end: Offset.zero,
                        ).animate(curvedAnimation),
                        child: FadeTransition(
                          opacity: curvedAnimation,
                          child: child,
                        ),
                      );
                    },
                    child: selectedEl != null
                        ? KeyedSubtree(
                            key: ValueKey(selectedEl.id),
                            child: _buildInspectorToolbar(selectedEl, isDark),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('empty_inspector'),
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  // --- INSPECTOR TOOLBAR ---

  Widget _buildInspectorToolbar(WriterElement el, bool isDark) {
    return Container(
      margin: EdgeInsets.only(left: 16.w, right: 16.w, bottom: 20.h),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xE61E1E24)
            : Colors.white.withValues(alpha: 0.95),
        borderRadius: allradius(18.r),
        border: Border.all(
          color: isDark ? Colors.white10 : Colors.grey.shade200,
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 14.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  "${el.type.name.toUpperCase()} OVERLAY OPTIONS",
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.sp,
                    letterSpacing: 0.8,
                    color: isDark ? Colors.white70 : Colors.black54,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.check_rounded, color: Colors.green),
                    tooltip: "Confirm / Done",
                    onPressed: () {
                      setState(() {
                        _selectedElementId = null;
                      });
                    },
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.redAccent,
                    ),
                    tooltip: "Delete",
                    onPressed: () => _deleteElement(el.id),
                  ),
                ],
              ),
            ],
          ),
          const Divider(),
          if (el.type == ElementType.image) _buildImageInspector(el),
          if (el.type == ElementType.shape) _buildShapeInspector(el, isDark),
        ],
      ),
    );
  }

  // Image manipulation panel (rotation, crop)
  Widget _buildImageInspector(WriterElement el) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.rotate_right_rounded, size: 20),
            Gap(8.w),
            const Text("Rotation"),
            Expanded(
              child: Slider(
                value: el.rotation,
                min: 0,
                max: 360,
                divisions: 36,
                onChanged: (val) {
                  _updateElement(el.copyWith(rotation: val));
                },
              ),
            ),
            Text("${el.rotation.toInt()}°"),
          ],
        ),
        const Text("Crop Controls (Percent)"),
        Row(
          children: [
            const Text("L:"),
            Expanded(
              child: Slider(
                value: el.cropLeft,
                min: 0,
                max: 0.9,
                onChanged: (val) {
                  if (val + el.cropRight < 1.0) {
                    _updateElement(el.copyWith(cropLeft: val));
                  }
                },
              ),
            ),
            const Text("R:"),
            Expanded(
              child: Slider(
                value: el.cropRight,
                min: 0,
                max: 0.9,
                onChanged: (val) {
                  if (el.cropLeft + val < 1.0) {
                    _updateElement(el.copyWith(cropRight: val));
                  }
                },
              ),
            ),
          ],
        ),
        Row(
          children: [
            const Text("T:"),
            Expanded(
              child: Slider(
                value: el.cropTop,
                min: 0,
                max: 0.9,
                onChanged: (val) {
                  if (val + el.cropBottom < 1.0) {
                    _updateElement(el.copyWith(cropTop: val));
                  }
                },
              ),
            ),
            const Text("B:"),
            Expanded(
              child: Slider(
                value: el.cropBottom,
                min: 0,
                max: 0.9,
                onChanged: (val) {
                  if (el.cropTop + val < 1.0) {
                    _updateElement(el.copyWith(cropBottom: val));
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  // Shapes panel
  Widget _buildShapeInspector(WriterElement el, bool isDark) {
    final fillColor = el.fillColorValue != null
        ? Color(el.fillColorValue!)
        : Colors.transparent;
    final borderColor = el.borderColorValue != null
        ? Color(el.borderColorValue!)
        : Colors.black;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Shape Type Toggles
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text("Shape Type: "),
            Flexible(
              child: SegmentedButton<ShapeType>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ShapeType.rectangle,
                    label: Text("Rect"),
                  ),
                  ButtonSegment(value: ShapeType.circle, label: Text("Circle")),
                  ButtonSegment(value: ShapeType.oval, label: Text("Oval")),
                ],
                selected: {el.shapeType ?? ShapeType.rectangle},
                onSelectionChanged: (val) {
                  _updateElement(el.copyWith(shapeType: val.first));
                },
              ),
            ),
          ],
        ),
        Gap(12.h),

        // Border Width
        Row(
          children: [
            const Text("Border Width:"),
            Expanded(
              child: Slider(
                value: el.borderWidth,
                min: 0,
                max: 10,
                onChanged: (val) {
                  _updateElement(el.copyWith(borderWidth: val));
                },
              ),
            ),
            Text(el.borderWidth.toStringAsFixed(1)),
          ],
        ),

        // Fill Color
        const Text("Fill Color:"),
        _buildShapeColorPicker(
          selectedColor: fillColor,
          onColorChanged: (newColor) {
            _updateElement(el.copyWith(fillColorValue: newColor.toARGB32()));
          },
        ),
        Gap(8.h),

        // Border Color
        const Text("Border Color:"),
        _buildShapeColorPicker(
          selectedColor: borderColor,
          onColorChanged: (newColor) {
            _updateElement(el.copyWith(borderColorValue: newColor.toARGB32()));
          },
        ),
      ],
    );
  }

  Widget _buildShapeColorPicker({
    required Color selectedColor,
    required ValueChanged<Color> onColorChanged,
  }) {
    final presets = [
      Colors.transparent,
      Colors.black,
      Colors.white,
      Colors.red,
      Colors.orange,
      Colors.yellow,
      Colors.green,
      Colors.blue,
      Colors.purple,
      Colors.teal,
    ];
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: presets.map((color) {
              final isSelected =
                  selectedColor.withValues(alpha: 1.0) ==
                  color.withValues(alpha: 1.0);
              return GestureDetector(
                onTap: () {
                  onColorChanged(color.withValues(alpha: selectedColor.a));
                },
                child: Container(
                  margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 4.h),
                  width: 24.r,
                  height: 24.r,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? Colors.blue : Colors.grey.shade400,
                      width: isSelected ? 2.5 : 1,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        Row(
          children: [
            const Text("Opacity:"),
            Expanded(
              child: Slider(
                value: selectedColor.a,
                min: 0.0,
                max: 1.0,
                onChanged: (val) {
                  onColorChanged(selectedColor.withValues(alpha: val));
                },
              ),
            ),
            Text("${(selectedColor.a * 100).toInt()}%"),
          ],
        ),
      ],
    );
  }
}
