import 'package:material_ui/material_ui.dart';

const purple = Color(0xff6746e5);
const lilac = Color(0xfff0ecff);
const paper = Color(0xfff5f6fa);
const ink = Color(0xff1d2236);
const muted = Color(0xff696f84);
const border = Color(0xffe4e6ef);
const dim = TextStyle(color: muted, fontSize: 13);
const bold = TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w600);
const divider = VerticalDivider(width: 28, indent: 12, endIndent: 12);
const radius = BorderRadius.all(Radius.circular(9));

ThemeData studioTheme() => ThemeData(
  fontFamily: 'DemoSans',
  scaffoldBackgroundColor: paper,
  colorScheme: ColorScheme.fromSeed(seedColor: purple).copyWith(
    primary: purple,
    surface: Colors.white,
    onSurface: ink,
    outlineVariant: border,
  ),
  iconTheme: const IconThemeData(size: 20, color: muted),
  dividerTheme: const DividerThemeData(color: border, thickness: 1, space: 1),
  popupMenuTheme: const PopupMenuThemeData(
    shape: RoundedRectangleBorder(borderRadius: radius),
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 5,
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      shape: const RoundedRectangleBorder(borderRadius: radius),
      padding: const EdgeInsets.symmetric(horizontal: 17),
      minimumSize: const Size(0, 48),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: ink,
      side: const BorderSide(color: border),
      shape: const RoundedRectangleBorder(borderRadius: radius),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      minimumSize: const Size(0, 40),
    ),
  ),
  sliderTheme: const SliderThemeData(
    trackHeight: 4,
    padding: EdgeInsets.symmetric(horizontal: 6),
    inactiveTrackColor: border,
    activeTrackColor: purple,
    thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0),
    overlayShape: RoundSliderOverlayShape(overlayRadius: 13),
    trackShape: RoundedRectSliderTrackShape(),
  ),
);

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: border),
      borderRadius: BorderRadius.circular(15),
    ),
    child: child,
  );
}

Widget tool(
  String tip,
  IconData icon,
  VoidCallback? onTap, {
  bool active = false,
  double size = 20,
}) => IconButton(
  tooltip: tip,
  onPressed: onTap,
  icon: Icon(icon, size: size),
  color: active ? purple : muted,
  style: IconButton.styleFrom(
    minimumSize: const Size.square(36),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: const RoundedRectangleBorder(borderRadius: radius),
  ),
);

class Segments<T> extends StatelessWidget {
  const Segments(this.options, this.selected, this.onChanged, {super.key});
  final Map<T, Widget> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 38,
    padding: const EdgeInsets.all(3),
    decoration: const BoxDecoration(
      color: Color(0xfff1f2f7),
      borderRadius: radius,
    ),
    child: Row(
      children: [
        for (final item in options.entries)
          Expanded(
            child: Semantics(
              button: true,
              selected: selected == item.key,
              child: Material(
                color: item.key == selected ? Colors.white : Colors.transparent,
                elevation: item.key == selected ? 1 : 0,
                shadowColor: const Color(0x44535875),
                borderRadius: BorderRadius.circular(7),
                child: InkWell(
                  borderRadius: BorderRadius.circular(7),
                  onTap: () => onChanged(item.key),
                  child: Center(
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: item.key == selected ? purple : muted,
                      ),
                      child: item.value,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class Choice<T> extends StatelessWidget {
  const Choice(this.items, this.value, this.onChanged, {super.key, this.tip});
  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onChanged;
  final String? tip;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tip ?? '选择',
    position: PopupMenuPosition.under,
    initialValue: value,
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final option in items.entries)
        PopupMenuItem(value: option.key, height: 40, child: Text(option.value)),
    ],
    child: Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        border: Border.all(color: border),
        borderRadius: radius,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              items[value]!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: muted),
        ],
      ),
    ),
  );
}

void message(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis),
      ),
    );
}

Widget setting(String label, Widget field) => Row(
  children: [
    SizedBox(width: 86, child: Text(label, style: dim)),
    Expanded(child: field),
  ],
);
