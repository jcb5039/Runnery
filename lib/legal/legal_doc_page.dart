import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design_system/app_colors.dart';
import '../design_system/app_text_styles.dart';
import 'legal_docs.dart';
import 'legal_header.dart';

/// 약관 문서 보기(시안 25-6 개인정보 처리방침): 시행일, 첫 문단, 목차(눌러서 이동), 번호 붙은 본문.
/// 서비스 이용약관과 위치기반서비스 이용약관도 같은 모양으로 보여 줍니다.
class LegalDocPage extends StatefulWidget {
  const LegalDocPage({super.key, required this.doc, this.bundle});

  final LegalDoc doc;

  /// 테스트용. 기본값은 rootBundle.
  final AssetBundle? bundle;

  static Future<void> open(BuildContext context, LegalDoc doc) =>
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => LegalDocPage(doc: doc)),
      );

  @override
  State<LegalDocPage> createState() => _LegalDocPageState();
}

class _LegalDocPageState extends State<LegalDocPage> {
  LegalText? _text;
  bool _failed = false;
  final _keys = <GlobalKey>[];

  @override
  void initState() {
    super.initState();
    (widget.bundle ?? rootBundle)
        .loadString(widget.doc.asset)
        .then((s) {
          if (!mounted) return;
          final t = LegalText.parse(s);
          setState(() {
            _text = t;
            _keys
              ..clear()
              ..addAll(List.generate(t.sections.length, (_) => GlobalKey()));
          });
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  void _jump(int i) {
    final c = _keys[i].currentContext;
    if (c != null) {
      Scrollable.ensureVisible(
        c,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          LegalHeader(title: widget.doc.title),
          Expanded(child: _body()),
        ],
      ),
    ),
  );

  Widget _body() {
    final t = _text;
    if (_failed) {
      return Center(
        child: Text(
          '문서를 불러오지 못했어요',
          style: legalBody.copyWith(color: AppColors.textTertiary),
        ),
      );
    }
    if (t == null) return const SizedBox.shrink();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        40 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (t.effectiveDate != null)
            Row(
              children: [
                Text(
                  '시행일',
                  style: legalBody.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textTertiary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  t.effectiveDate!,
                  style: legalBody.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          for (final p in t.intro)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                p,
                style: legalBody.copyWith(
                  fontSize: 15,
                  height: 1.55,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          const SizedBox(height: 20),
          // 목차
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.divider)),
            ),
            child: Column(
              children: [
                for (var i = 0; i < t.sections.length; i++)
                  _IndexRow(
                    number: i + 1,
                    title: t.sections[i].title,
                    onTap: () => _jump(i),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < t.sections.length; i++)
            _SectionView(key: _keys[i], number: i + 1, section: t.sections[i]),
        ],
      ),
    );
  }
}

/// 본문 글자: Pretendard 14, 줄 간격 1.6, 자간 -0.01em.
TextStyle get legalBody => TextStyle(
  fontFamily: AppTextStyles.bodyFontFamily,
  fontSize: 14,
  height: 1.6,
  letterSpacing: -0.14,
  color: AppColors.textSecondary,
);

/// 01, 02 … 번호: Archivo 좁은 폭(75%), 600.
TextStyle _numberStyle(double size) => TextStyle(
  fontFamily: AppTextStyles.numberFontFamily,
  fontVariations: const [FontVariation('wdth', 75)],
  fontWeight: FontWeight.w600,
  fontSize: size,
  letterSpacing: -0.01 * size,
  fontFeatures: const [FontFeature.tabularFigures()],
  color: AppColors.textTertiary,
);

String _two(int n) => n.toString().padLeft(2, '0');

class _IndexRow extends StatelessWidget {
  const _IndexRow({
    required this.number,
    required this.title,
    required this.onTap,
  });
  final int number;
  final String title;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$number. $title',
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: [
            Text(_two(number), style: _numberStyle(15)),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  title,
                  style: legalBody.copyWith(
                    fontSize: 15,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 16, color: AppColors.textTertiary),
          ],
        ),
      ),
    ),
  );
}

class _SectionView extends StatelessWidget {
  const _SectionView({super.key, required this.number, required this.section});
  final int number;
  final LegalSection section;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 22),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.divider)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(_two(number), style: _numberStyle(17)),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  section.title,
                  style: legalBody.copyWith(
                    fontSize: 17,
                    height: 1.4,
                    letterSpacing: -0.255,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
        for (final b in section.blocks)
          Padding(padding: const EdgeInsets.only(top: 10), child: _block(b)),
      ],
    ),
  );

  Widget _block(LegalBlock b) => switch (b) {
    LegalParagraph(:final text) => Text(text, style: legalBody),
    LegalSubheading(:final text) => Text(
      text,
      style: legalBody.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
      ),
    ),
    LegalListItem(:final marker, :final text) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 18, child: Text(marker, style: legalBody)),
        Expanded(child: Text(text, style: legalBody)),
      ],
    ),
    LegalTable(:final header, :final rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final r in rows) _tableRow(header, r)],
    ),
  };

  // 표는 좁은 화면에서 읽기 쉽게 행마다 '첫 칸(굵게) + 나머지 칸(이름: 값)'으로 보여 줍니다(시안 25-5 모양).
  Widget _tableRow(List<String> header, List<String> row) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.divider)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          row.first,
          style: legalBody.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        for (var i = 1; i < row.length && i < header.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 64,
                  child: Text(
                    header[i],
                    style: legalBody.copyWith(
                      fontSize: 13,
                      height: 1.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    row[i],
                    style: legalBody.copyWith(
                      fontSize: 13,
                      height: 1.5,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// 마크다운 읽기: docs/ 문서에 쓰는 만큼만(제목, 문단, 목록, 표) 다룹니다.

sealed class LegalBlock {
  const LegalBlock();
}

class LegalParagraph extends LegalBlock {
  const LegalParagraph(this.text);
  final String text;
}

class LegalSubheading extends LegalBlock {
  const LegalSubheading(this.text);
  final String text;
}

class LegalListItem extends LegalBlock {
  const LegalListItem(this.marker, this.text);
  final String marker, text;
}

class LegalTable extends LegalBlock {
  const LegalTable(this.header, this.rows);
  final List<String> header;
  final List<List<String>> rows;
}

class LegalSection {
  LegalSection(this.title);
  final String title;
  final blocks = <LegalBlock>[];
}

class LegalText {
  LegalText({
    required this.effectiveDate,
    required this.intro,
    required this.sections,
  });

  final String? effectiveDate;
  final List<String> intro;
  final List<LegalSection> sections;

  /// 문서 제목(#), 초안 안내(>)는 빼고, '## 1. 제목'의 앞 번호는 화면이 다시 붙이므로 뗍니다.
  static LegalText parse(String source) {
    String? date;
    final intro = <String>[];
    final sections = <LegalSection>[];
    final lines = source.split('\n');
    var i = 0;
    void add(LegalBlock b) {
      if (sections.isEmpty) {
        if (b is LegalParagraph) intro.add(b.text);
      } else {
        sections.last.blocks.add(b);
      }
    }

    while (i < lines.length) {
      final line = lines[i].trimRight();
      if (line.trim().isEmpty ||
          line.startsWith('> ') ||
          line == '>' ||
          RegExp(r'^# ').hasMatch(line)) {
        i++;
        continue;
      }
      final dateMatch = RegExp(r'^시행일:\s*(.+)$').firstMatch(line);
      if (dateMatch != null && sections.isEmpty && date == null) {
        date = clean(dateMatch.group(1)!);
        i++;
        continue;
      }
      final h2 = RegExp(r'^## (?:\d+\.\s*)?(.+)$').firstMatch(line);
      if (h2 != null) {
        sections.add(LegalSection(clean(h2.group(1)!)));
        i++;
        continue;
      }
      final h3 = RegExp(r'^###+ (.+)$').firstMatch(line);
      if (h3 != null) {
        add(LegalSubheading(clean(h3.group(1)!)));
        i++;
        continue;
      }
      if (line.startsWith('|')) {
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trimLeft().startsWith('|')) {
          final cells = lines[i]
              .trim()
              .replaceAll(RegExp(r'^\||\|$'), '')
              .split('|')
              .map((c) => clean(c.trim()))
              .toList();
          if (!cells.every((c) => RegExp(r'^:?-+:?$').hasMatch(c))) {
            rows.add(cells);
          }
          i++;
        }
        if (rows.length > 1) add(LegalTable(rows.first, rows.sublist(1)));
        continue;
      }
      final bullet = RegExp(r'^\s*[-*] (.+)$').firstMatch(line);
      if (bullet != null) {
        add(LegalListItem('•', clean(bullet.group(1)!)));
        i++;
        continue;
      }
      final ordered = RegExp(r'^\s*(\d+)\. (.+)$').firstMatch(line);
      if (ordered != null) {
        add(LegalListItem('${ordered.group(1)}.', clean(ordered.group(2)!)));
        i++;
        continue;
      }
      // 문단: 빈 줄이나 다른 블록이 나올 때까지 이어 붙입니다.
      final para = <String>[line.trim()];
      i++;
      while (i < lines.length) {
        final next = lines[i].trimRight();
        if (next.trim().isEmpty ||
            RegExp(r'^(#|\||\s*[-*] |\s*\d+\. |> )').hasMatch(next)) {
          break;
        }
        para.add(next.trim());
        i++;
      }
      add(LegalParagraph(clean(para.join(' '))));
    }
    return LegalText(effectiveDate: date, intro: intro, sections: sections);
  }

  /// 굵게(**), 코드(`), 따옴표 강조를 떼고, 아직 정하지 않은 칸([확인 필요: X])은 'X 미정'으로 보여 줍니다.
  static String clean(String s) => s
      .replaceAll('**', '')
      .replaceAll('`', '')
      .replaceAllMapped(
        RegExp(r'\[확인 필요(?::\s*([^\]]+))?\]'),
        (m) => m.group(1) == null ? '미정' : '${m.group(1)} 미정',
      )
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)]+)\)'), (m) => m.group(1)!);
}
