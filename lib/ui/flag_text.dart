import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';

/// Renders country regional-indicator pairs as actual flag images instead of platform emoji.
class FlagText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;

  const FlagText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  @override
  Widget build(BuildContext context) {
    final runes = text.runes.toList(growable: false);
    final spans = <InlineSpan>[];
    final plain = StringBuffer();

    void flush() {
      if (plain.isEmpty) return;
      spans.add(TextSpan(text: plain.toString()));
      plain.clear();
    }

    for (var i = 0; i < runes.length; i++) {
      final first = runes[i];
      if (first >= 0x1F1E6 && first <= 0x1F1FF &&
          i + 1 < runes.length &&
          runes[i + 1] >= 0x1F1E6 && runes[i + 1] <= 0x1F1FF) {
        flush();
        final country = String.fromCharCodes([
          first - 0x1F1E6 + 0x41,
          runes[++i] - 0x1F1E6 + 0x41,
        ]);
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: _GlossyCountryFlag(
              countryCode: country,
              width: 18,
              height: 12,
            ),
          ),
        ));
      } else {
        plain.writeCharCode(first);
      }
    }
    flush();

    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: maxLines == null,
    );
  }
}

/// A small, glossy treatment shared by inline and standalone country flags.
class _GlossyCountryFlag extends StatelessWidget {
  final String countryCode;
  final double height;
  final double width;

  const _GlossyCountryFlag({
    required this.countryCode,
    required this.height,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(2);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CountryFlag.fromCountryCode(
              countryCode,
              theme: ImageTheme(width: width, height: height),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.38, 1],
                  colors: [
                    Color(0x66FFFFFF),
                    Color(0x00FFFFFF),
                    Color(0x26000000),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.42),
                  width: 0.55,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small rectangular image flag for IP rows.
class CountryFlagImage extends StatelessWidget {
  final String countryCode;
  final double height;
  final double width;

  const CountryFlagImage({
    super.key,
    required this.countryCode,
    this.height = 14,
    this.width = 21,
  });

  @override
  Widget build(BuildContext context) => _GlossyCountryFlag(
    countryCode: countryCode,
    height: height,
    width: width,
  );
}
