import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/theme/app_colors.dart';
import 'resume_pdf_viewer_screen.dart';

class ResumeSection extends StatefulWidget {
  final Function(PlatformFile)? onUpload;
  final String? resumeUrl;

  const ResumeSection({super.key, this.onUpload, this.resumeUrl});

  @override
  State<ResumeSection> createState() => _ResumeSectionState();
}

class _ResumeSectionState extends State<ResumeSection> {
  String? _fileName;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.resumeUrl != null && widget.resumeUrl!.isNotEmpty) {
      _fileName = _extractFileName(widget.resumeUrl!);
    }
  }

  @override
  void didUpdateWidget(ResumeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resumeUrl != oldWidget.resumeUrl) {
      setState(() {
        if (widget.resumeUrl != null && widget.resumeUrl!.isNotEmpty) {
          _fileName = _fileName ?? _extractFileName(widget.resumeUrl!);
        } else {
          _fileName = null;
        }
      });
    }
  }

  String _extractFileName(String url) {
    try {
      final uri = Uri.parse(url);
      final pathSegments = uri.pathSegments;
      if (pathSegments.isNotEmpty) {
        final last = Uri.decodeComponent(pathSegments.last);
        final base = last.split('/').last;
        if (base.contains('.')) return base;
      }
    } catch (_) {}
    return 'Attached Resume';
  }

  Future<void> _pickFile() async {
    FilePickerResult? result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'doc', 'docx'],
    );

    if (result != null) {
      setState(() {
        _fileName = result.files.single.name;
      });
      widget.onUpload?.call(result.files.single);
    }
  }

  Future<Uint8List> _loadPdfBytes(String url) async {
    try {
      // 1. Check local file system first
      final localFile = File(url);
      if (await localFile.exists()) {
        return await localFile.readAsBytes();
      }

      // 2. Fetch from network URL
      final uri = Uri.parse(url);
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        return response.bodyBytes;
      } else {
        throw Exception('Failed to load PDF from server (HTTP ${response.statusCode})');
      }
    } catch (e) {
      throw Exception('Could not fetch resume PDF: $e');
    }
  }

  Future<void> _viewResume() async {
    if (widget.resumeUrl == null || widget.resumeUrl!.isEmpty) return;

    final url = widget.resumeUrl!;
    final isDoc = url.toLowerCase().contains('.doc') || url.toLowerCase().contains('.docx');

    if (isDoc) {
      // For Word documents, download and open in system document handler
      _openDocFile();
      return;
    }

    // For PDF files, open in the proper in-app PDF Viewer screen
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ResumePdfViewerScreen(
          title: 'Attached Resume',
          fileName: _fileName ?? 'Attached_Resume.pdf',
          buildPdf: (format) => _loadPdfBytes(url),
        ),
      ),
    );
  }

  Future<void> _openDocFile() async {
    if (widget.resumeUrl == null) return;
    setState(() => _isLoading = true);

    try {
      final Uri uri = Uri.parse(widget.resumeUrl!);
      final response = await http.get(uri);

      if (response.statusCode == 200) {
        final directory = await getTemporaryDirectory();
        String extension = widget.resumeUrl!.toLowerCase().contains('.docx') ? 'docx' : 'doc';
        final filePath = '${directory.path}/resume.$extension';
        final file = File(filePath);
        await file.writeAsBytes(response.bodyBytes);

        final result = await OpenFilex.open(filePath);
        if (result.type != ResultType.done && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not open file: ${result.message}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error opening document: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _downloadResume() async {
    if (widget.resumeUrl == null || widget.resumeUrl!.isEmpty) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final Uri uri = Uri.parse(widget.resumeUrl!);
      final response = await http.get(uri);

      if (response.statusCode == 200) {
        final directory = await getApplicationDocumentsDirectory();
        String extension = 'pdf';
        if (widget.resumeUrl!.toLowerCase().contains('.docx')) {
          extension = 'docx';
        } else if (widget.resumeUrl!.toLowerCase().contains('.doc')) {
          extension = 'doc';
        }

        final fileName = 'Attached_Resume_${DateTime.now().millisecondsSinceEpoch}.$extension';
        final filePath = '${directory.path}/$fileName';
        final file = File(filePath);
        await file.writeAsBytes(response.bodyBytes);

        if (mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('CV downloaded successfully!'),
              backgroundColor: AppColors.successLight,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Failed to download CV. Please try again.'),
              backgroundColor: AppColors.error,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 3),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to download CV. Please try again.'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasResume = widget.resumeUrl != null && widget.resumeUrl!.isNotEmpty;

    if (!hasResume) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
          borderRadius: BorderRadius.circular(12),
          color: isDark ? AppColors.cardDark : AppColors.cardLight,
        ),
        child: Row(
          children: [
            _isLoading
                ? const SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    Icons.description_outlined,
                    color: isDark
                        ? AppColors.primaryDark
                        : AppColors.primaryLight,
                    size: 32,
                  ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No resume uploaded',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? AppColors.textMainDark
                          : AppColors.textMainLight,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Upload your CV/Resume to apply for jobs',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? AppColors.textSubDark
                          : AppColors.textSubLight,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _isLoading ? null : _pickFile,
              style: TextButton.styleFrom(
                foregroundColor: isDark
                    ? AppColors.primaryDark
                    : AppColors.primaryLight,
              ),
              child: const Text('Upload'),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
        ),
        borderRadius: BorderRadius.circular(12),
        color: isDark ? AppColors.cardDark : AppColors.cardLight,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: _isLoading ? null : _viewResume,
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: (isDark ? AppColors.primaryDark : AppColors.primaryLight).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: _isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.picture_as_pdf,
                          color: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                          size: 24,
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fileName ?? 'Attached Resume',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Manual resume attachment',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.visibility_outlined, size: 14),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Open', style: TextStyle(fontSize: 12)),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    side: BorderSide(
                      color: isDark ? AppColors.borderDark : AppColors.borderLight,
                    ),
                  ),
                  onPressed: _isLoading ? null : _viewResume,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.download_outlined, size: 14),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Download', style: TextStyle(fontSize: 12)),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    side: BorderSide(
                      color: isDark ? AppColors.borderDark : AppColors.borderLight,
                    ),
                  ),
                  onPressed: _isLoading ? null : _downloadResume,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.sync, size: 14),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Replace', style: TextStyle(fontSize: 12)),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    side: BorderSide(
                      color: isDark ? AppColors.borderDark : AppColors.borderLight,
                    ),
                  ),
                  onPressed: _isLoading ? null : _pickFile,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
