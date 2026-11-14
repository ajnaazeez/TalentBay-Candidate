import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/ai_cv_model.dart';

class AtsCvPdfGenerator {
  /// Generates ATS-Compliant PDF document bytes.
  /// Follows strict ATS guidelines: single-column layout, standard fonts, clear headings,
  /// standard bullet points, and no graphical elements that obstruct text parsers.
  static Future<Uint8List> generatePdfBytes(AiCvModel cv, {bool isWatermarked = false}) async {
    final pdf = pw.Document();

    final fontRegular = pw.Font.helvetica();
    final fontBold = pw.Font.helveticaBold();
    final fontItalic = pw.Font.helveticaOblique();

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 36),
          buildBackground: isWatermarked
              ? (context) => pw.FullPage(
                    ignoreMargins: true,
                    child: pw.Center(
                      child: pw.Transform.rotateBox(
                        angle: 0.785398, // 45 degrees
                        child: pw.Text(
                          'TALENTBAY PREVIEW',
                          style: pw.TextStyle(
                            font: fontBold,
                            fontSize: 44,
                            color: const PdfColor(0.7, 0.7, 0.7, 0.25),
                          ),
                        ),
                      ),
                    ),
                  )
              : null,
        ),
        footer: (context) => _buildFooter(context, fontRegular),
        build: (context) => [
          // 1. Header (Name, Target Role, Contact Details)
          _buildHeader(cv, fontRegular, fontBold),
          pw.SizedBox(height: 14),

          // 2. Professional Summary
          if (cv.summary.trim().isNotEmpty) ...[
            _buildSectionHeading('PROFESSIONAL SUMMARY', fontBold),
            pw.SizedBox(height: 5),
            pw.Text(
              cv.summary.trim(),
              style: pw.TextStyle(
                font: fontRegular,
                fontSize: 9.5,
                lineSpacing: 2,
                color: PdfColors.black,
              ),
              textAlign: pw.TextAlign.justify,
            ),
            pw.SizedBox(height: 12),
          ],

          // 3. Technical Skills
          if (cv.skillCategories.isNotEmpty) ...[
            _buildSectionHeading('TECHNICAL SKILLS', fontBold),
            pw.SizedBox(height: 5),
            ...cv.skillCategories.map((cat) {
              return pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '${cat.category}: ',
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: 9.5,
                        color: PdfColors.black,
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        cat.skills.join(', '),
                        style: pw.TextStyle(
                          font: fontRegular,
                          fontSize: 9.5,
                          color: PdfColors.black,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            pw.SizedBox(height: 12),
          ],

          // 4. Work Experience
          if (cv.workExperience.isNotEmpty) ...[
            _buildSectionHeading('WORK EXPERIENCE', fontBold),
            pw.SizedBox(height: 5),
            ...cv.workExperience.map((exp) {
              return _buildExperienceItem(exp, fontRegular, fontBold, fontItalic);
            }),
            pw.SizedBox(height: 8),
          ],

          // 5. Internship Experience (if any)
          if (cv.internships.isNotEmpty) ...[
            _buildSectionHeading('INTERNSHIP EXPERIENCE', fontBold),
            pw.SizedBox(height: 5),
            ...cv.internships.map((intern) {
              return _buildExperienceItem(intern, fontRegular, fontBold, fontItalic);
            }),
            pw.SizedBox(height: 8),
          ],

          // 6. Projects
          if (cv.projects.isNotEmpty) ...[
            _buildSectionHeading('PROJECTS', fontBold),
            pw.SizedBox(height: 5),
            ...cv.projects.map((proj) {
              return _buildProjectItem(proj, fontRegular, fontBold, fontItalic);
            }),
            pw.SizedBox(height: 8),
          ],

          // 7. Education
          if (cv.education.isNotEmpty) ...[
            _buildSectionHeading('EDUCATION', fontBold),
            pw.SizedBox(height: 5),
            ...cv.education.map((edu) {
              return _buildEducationItem(edu, fontRegular, fontBold, fontItalic);
            }),
            pw.SizedBox(height: 8),
          ],

          // 8. Certifications
          if (cv.certifications.isNotEmpty) ...[
            _buildSectionHeading('CERTIFICATIONS', fontBold),
            pw.SizedBox(height: 5),
            ...cv.certifications.map((cert) {
              return pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    _buildBulletMarker(),
                    pw.Expanded(
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(
                              text: cert.name,
                              style: pw.TextStyle(font: fontBold, fontSize: 9.5),
                            ),
                            pw.TextSpan(
                              text: ' - ${cert.organization}',
                              style: pw.TextStyle(font: fontRegular, fontSize: 9.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (cert.issueDate.isNotEmpty)
                      pw.Text(
                        cert.issueDate,
                        style: pw.TextStyle(
                          font: fontRegular,
                          fontSize: 9,
                          color: PdfColors.grey700,
                        ),
                      ),
                  ],
                ),
              );
            }),
            pw.SizedBox(height: 8),
          ],

          // 9. Achievements
          if (cv.achievements.isNotEmpty) ...[
            _buildSectionHeading('HONORS & ACHIEVEMENTS', fontBold),
            pw.SizedBox(height: 5),
            ...cv.achievements.map((ach) {
              return pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    _buildBulletMarker(),
                    pw.Expanded(
                      child: pw.Text(
                        ach,
                        style: pw.TextStyle(font: fontRegular, fontSize: 9.5),
                      ),
                    ),
                  ],
                ),
              );
            }),
            pw.SizedBox(height: 8),
          ],

          // 10. Languages
          if (cv.languages.isNotEmpty) ...[
            _buildSectionHeading('LANGUAGES', fontBold),
            pw.SizedBox(height: 5),
            pw.Text(
              cv.languages.map((l) => '${l.name} (${l.proficiency})').join('   |   '),
              style: pw.TextStyle(font: fontRegular, fontSize: 9.5),
            ),
          ],
        ],
      ),
    );

    return pdf.save();
  }

  static pw.Widget _buildBulletMarker() {
    return pw.Container(
      width: 3.5,
      height: 3.5,
      margin: const pw.EdgeInsets.only(top: 4, right: 6),
      decoration: const pw.BoxDecoration(
        color: PdfColors.black,
        shape: pw.BoxShape.circle,
      ),
    );
  }

  static pw.Widget _buildHeader(AiCvModel cv, pw.Font fontRegular, pw.Font fontBold) {
    final contactParts = <String>[];
    if (cv.email.isNotEmpty) contactParts.add(cv.email);
    if (cv.phone.isNotEmpty) contactParts.add(cv.phone);
    if (cv.location.isNotEmpty) contactParts.add(cv.location);

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Text(
          cv.fullName.toUpperCase(),
          style: pw.TextStyle(
            font: fontBold,
            fontSize: 20,
            letterSpacing: 1.2,
            color: PdfColors.black,
          ),
          textAlign: pw.TextAlign.center,
        ),
        if (cv.targetJobRole.isNotEmpty) ...[
          pw.SizedBox(height: 3),
          pw.Text(
            cv.targetJobRole.toUpperCase(),
            style: pw.TextStyle(
              font: fontBold,
              fontSize: 11,
              letterSpacing: 0.8,
              color: PdfColors.grey800,
            ),
            textAlign: pw.TextAlign.center,
          ),
        ],
        pw.SizedBox(height: 5),
        pw.Text(
          contactParts.join('  |  '),
          style: pw.TextStyle(
            font: fontRegular,
            fontSize: 9.5,
            color: PdfColors.grey800,
          ),
          textAlign: pw.TextAlign.center,
        ),
        pw.SizedBox(height: 8),
        pw.Divider(thickness: 1, color: PdfColors.grey400),
      ],
    );
  }

  static pw.Widget _buildSectionHeading(String title, pw.Font fontBold) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          title,
          style: pw.TextStyle(
            font: fontBold,
            fontSize: 11,
            letterSpacing: 0.6,
            color: PdfColors.black,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Divider(thickness: 0.75, color: PdfColors.grey500),
      ],
    );
  }

  static pw.Widget _buildExperienceItem(
    AiCvExperience exp,
    pw.Font fontRegular,
    pw.Font fontBold,
    pw.Font fontItalic,
  ) {
    final dateRange = '${exp.startDate} - ${exp.endDate}';

    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  exp.jobTitle,
                  style: pw.TextStyle(font: fontBold, fontSize: 10),
                ),
              ),
              pw.Text(
                dateRange,
                style: pw.TextStyle(font: fontBold, fontSize: 9.5, color: PdfColors.grey800),
              ),
            ],
          ),
          pw.SizedBox(height: 1),
          pw.Text(
            exp.employmentType.isNotEmpty && exp.employmentType != 'Full-time'
                ? '${exp.companyName} (${exp.employmentType})'
                : exp.companyName,
            style: pw.TextStyle(font: fontItalic, fontSize: 9.5, color: PdfColors.grey800),
          ),
          pw.SizedBox(height: 3),
          ...exp.bulletPoints.map((bullet) {
            return pw.Padding(
              padding: const pw.EdgeInsets.only(left: 6, bottom: 2),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _buildBulletMarker(),
                  pw.Expanded(
                    child: pw.Text(
                      bullet,
                      style: pw.TextStyle(font: fontRegular, fontSize: 9, lineSpacing: 1.5),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  static pw.Widget _buildProjectItem(
    AiCvProject proj,
    pw.Font fontRegular,
    pw.Font fontBold,
    pw.Font fontItalic,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  proj.title,
                  style: pw.TextStyle(font: fontBold, fontSize: 10),
                ),
              ),
              if (proj.role.isNotEmpty)
                pw.Text(
                  proj.role,
                  style: pw.TextStyle(font: fontItalic, fontSize: 9, color: PdfColors.grey700),
                ),
            ],
          ),
          if (proj.technologies.isNotEmpty) ...[
            pw.SizedBox(height: 1),
            pw.Text(
              'Technologies: ${proj.technologies.join(', ')}',
              style: pw.TextStyle(font: fontItalic, fontSize: 8.5, color: PdfColors.grey700),
            ),
          ],
          pw.SizedBox(height: 3),
          ...proj.bulletPoints.map((bullet) {
            return pw.Padding(
              padding: const pw.EdgeInsets.only(left: 6, bottom: 2),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _buildBulletMarker(),
                  pw.Expanded(
                    child: pw.Text(
                      bullet,
                      style: pw.TextStyle(font: fontRegular, fontSize: 9, lineSpacing: 1.5),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  static pw.Widget _buildEducationItem(
    AiCvEducation edu,
    pw.Font fontRegular,
    pw.Font fontBold,
    pw.Font fontItalic,
  ) {
    final yearStr = (edu.startYear > 0 && edu.endYear > 0)
        ? '${edu.startYear} - ${edu.endYear}'
        : (edu.endYear > 0 ? '${edu.endYear}' : '');

    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  edu.degree + (edu.fieldOfStudy.isNotEmpty ? ' in ${edu.fieldOfStudy}' : ''),
                  style: pw.TextStyle(font: fontBold, fontSize: 10),
                ),
              ),
              if (yearStr.isNotEmpty)
                pw.Text(
                  yearStr,
                  style: pw.TextStyle(font: fontBold, fontSize: 9.5, color: PdfColors.grey800),
                ),
            ],
          ),
          pw.SizedBox(height: 1),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                edu.institution,
                style: pw.TextStyle(font: fontItalic, fontSize: 9.5, color: PdfColors.grey800),
              ),
              if (edu.grade != null && edu.grade!.isNotEmpty)
                pw.Text(
                  'Grade: ${edu.grade}',
                  style: pw.TextStyle(font: fontRegular, fontSize: 9, color: PdfColors.grey700),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildFooter(pw.Context context, pw.Font fontRegular) {
    return pw.Container(
      alignment: pw.Alignment.centerRight,
      margin: const pw.EdgeInsets.only(top: 10),
      child: pw.Text(
        'Page ${context.pageNumber} of ${context.pagesCount}',
        style: pw.TextStyle(font: fontRegular, fontSize: 8.5, color: PdfColors.grey600),
      ),
    );
  }

  /// Downloads and opens the generated PDF on the device.
  static Future<String> downloadAndOpenPdf(AiCvModel cv, BuildContext context, {bool isWatermarked = false}) async {
    final bytes = await generatePdfBytes(cv, isWatermarked: isWatermarked);
    final directory = await getApplicationDocumentsDirectory();

    final safeName = cv.fullName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_').toLowerCase();
    final filePath = '${directory.path}/ATS_Resume_${safeName}_${DateTime.now().millisecondsSinceEpoch}.pdf';

    final file = File(filePath);
    await file.writeAsBytes(bytes);

    try {
      await OpenFilex.open(filePath);
    } catch (e) {
      debugPrint('Error opening downloaded ATS PDF: $e');
    }

    return filePath;
  }

  /// Shares the PDF via native share sheet.
  static Future<void> sharePdf(AiCvModel cv, {bool isWatermarked = false}) async {
    final bytes = await generatePdfBytes(cv, isWatermarked: isWatermarked);
    final safeName = cv.fullName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_').toLowerCase();
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'ATS_Resume_$safeName.pdf',
    );
  }
}
