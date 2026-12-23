import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'icons.dart';
import 'models.dart';
import 'session.dart';
import 'theme.dart';

// ---------------------------------------------------------------- actions

void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

/// Runs something that talks to the server, shows the result, returns true when it worked.
Future<bool> attempt(BuildContext context, Future<void> Function() action, {String? done}) async {
  final messenger = ScaffoldMessenger.of(context);
  final session = context.read<AppSession>();
  void show(String m) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));
  try {
    await action();
    if (done != null) show(done);
    session.changed();
    return true;
  } catch (e) {
    show(friendlyError(e));
    return false;
  }
}

Future<void> openLink(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok) messenger.showSnackBar(const SnackBar(content: Text('This link could not be opened on your device.')));
}

Future<T?> push<T>(BuildContext context, Widget screen) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));

Future<bool> confirmDialog(BuildContext context, String title, String body, String action, {bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: d.c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        surfaceTintColor: Colors.transparent,
        title: Text(title, style: d.t.titleLarge),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(d, true),
            style: danger ? TextButton.styleFrom(foregroundColor: d.c.red) : null,
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Opens a bottom sheet that stays above the keyboard.
Future<T?> showSheet<T>(BuildContext context, {required String title, required Widget Function(BuildContext) builder}) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (s) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(s).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [Text(title, style: s.t.titleLarge), const SizedBox(height: 16), builder(s)],
          ),
        ),
      ),
    );

// ---------------------------------------------------------------- flag

/// The flag of Pakistan, drawn to the official 3:2 layout.
class PakistanFlag extends StatelessWidget {
  final double height;
  const PakistanFlag({super.key, this.height = 24});
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Flag of Pakistan',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(height * 0.12),
          child: CustomPaint(size: Size(height * 1.5, height), painter: _FlagPainter()),
        ),
      );
}

class _FlagPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    canvas.drawRect(Rect.fromLTWH(w / 4, 0, w * 3 / 4, h), Paint()..color = AppColors.flagGreen);
    final white = Paint()..color = Colors.white;
    final centre = Offset(w * 0.625, h / 2);
    final diagonal = Offset(h * 0.0707, -h * 0.0707);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: centre, radius: h * 0.3)),
        Path()..addOval(Rect.fromCircle(center: centre + diagonal, radius: h * 0.275)),
      ),
      white,
    );
    final star = Path();
    final s = centre + Offset(h * 0.135, -h * 0.135);
    for (var i = 0; i < 10; i++) {
      final r = h * (i.isEven ? 0.1 : 0.04);
      final p = s + Offset.fromDirection(-0.785 + i * 0.6283185, r);
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(star..close(), white);
    canvas.drawRect(Offset.zero & size, Paint()
      ..color = const Color(0x22000000)
      ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const PakistanFlag(height: 22),
        const SizedBox(width: 10),
        Text('RexolveX', style: context.t.titleLarge),
      ]);
}

/// A real photograph from assets/photos.
class Photo extends StatelessWidget {
  final String name;
  final Alignment alignment;
  const Photo(this.name, {super.key, this.alignment = Alignment.center});
  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/photos/$name.jpg',
        fit: BoxFit.cover,
        alignment: alignment,
        errorBuilder: (_, __, ___) => Container(color: AppColors.flagGreen, alignment: Alignment.center, child: const PakistanFlag(height: 72)),
      );
}

/// The colour family of a kind of company, so electricity always looks the same.
Tone categoryTone(String key) => switch (key) {
      'electricity' || 'road' || 'shopping' || 'light' || 'price' || 'restaurant' || 'construction' || 'fuel' || 'traffic' || 'parcel' || 'loan' => Tone.warn,
      'water' || 'telecom' || 'bank' || 'tax' || 'drain' || 'plane' || 'device' || 'wallet' || 'tv' || 'transport' || 'train' || 'passport' || 'exam' => Tone.info,
      'gas' || 'health' || 'police' || 'medicine' || 'fraud' || 'clothes' || 'pollution' => Tone.bad,
      _ => Tone.good,
    };

String sectorIcon(String sector) => switch (sector) {
      'Electricity' => 'electricity',
      'Gas' => 'gas',
      'Water and sanitation' => 'water',
      'Municipal' => 'office',
      'Documents' => 'document',
      'Banking' => 'bank',
      'Tax' => 'tax',
      'Telecom' => 'telecom',
      'Education' => 'school',
      'University' => 'university',
      'Health' => 'health',
      'Police' => 'police',
      'Online shopping' => 'shopping',
      'Food and rides' => 'restaurant',
      'Courier' => 'parcel',
      'Fuel' => 'fuel',
      'Roads and highways' => 'road',
      'Traffic and transport' => 'traffic',
      'Intercity buses' => 'transport',
      'Airlines and airports' => 'plane',
      'Land and property' => 'land',
      'Housing societies' => 'house',
      'Welfare and pensions' => 'welfare',
      'Food and medicine safety' => 'food',
      'Mobile wallets' => 'wallet',
      'Insurance' => 'insurance',
      'TV and media' => 'tv',
      'Supermarkets' => 'basket',
      'Clothing and shoes' => 'clothes',
      'Electronics and appliances' => 'device',
      'Cars and bikes' => 'vehicle',
      'Travel and Hajj' => 'travel',
      'Transport and post' => 'post',
      _ => '',
    };

/// Soft coloured square with the icon of a company.
class CompanyIcon extends StatelessWidget {
  final String icon;
  final double size;
  const CompanyIcon(this.icon, {super.key, this.size = 48});
  @override
  Widget build(BuildContext context) {
    final tone = categoryTone(icon);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: tone.bg(context.c), borderRadius: BorderRadius.circular(size * 0.12)),
      alignment: Alignment.center,
      child: CategoryPicture(icon, color: tone.fg(context.c), size: size * 0.58),
    );
  }
}

/// The logo of a company. Order: uploaded by the admin, shipped with the app, category icon.
class CompanyLogo extends StatelessWidget {
  final int departmentId;
  final double size;
  const CompanyLogo(this.departmentId, {super.key, this.size = 44});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSession>();
    final d = s.department(departmentId);
    final icon = CompanyIcon(sectorIcon(d.sector), size: size);
    final asset = s.logoAsset(d);
    if (d.logo == null && asset == null) return ExcludeSemantics(child: icon);
    Widget failed(BuildContext _, Object __, StackTrace? ___) => icon;
    final radius = BorderRadius.circular(size * 0.12);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: Colors.white, borderRadius: radius, border: Border.all(color: context.c.line)),
        child: ClipRRect(
          borderRadius: radius,
          child: Padding(
            padding: EdgeInsets.all(size * 0.1),
            child: d.logo != null
                ? Image.network(Api.logoUrl(d.logo!), fit: BoxFit.contain, errorBuilder: failed)
                : Image.asset(asset!, fit: BoxFit.contain, filterQuality: FilterQuality.medium, errorBuilder: failed),
          ),
        ),
      ),
    );
  }
}

/// Shows two lines and "... read more". A tap opens the rest.
class ReadMore extends StatefulWidget {
  final String text;
  final TextStyle style;
  final int lines;
  const ReadMore(this.text, {super.key, required this.style, this.lines = 2});
  @override
  State<ReadMore> createState() => _ReadMoreState();
}

class _ReadMoreState extends State<ReadMore> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final link = widget.style.copyWith(color: context.c.green, fontWeight: FontWeight.w800);
    TextSpan span(String text, String more) => TextSpan(style: widget.style, children: [TextSpan(text: text), if (more.isNotEmpty) TextSpan(text: more, style: link)]);
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context), maxLines: widget.lines);
      bool fits(TextSpan x) {
        painter.text = x;
        painter.layout(maxWidth: box.maxWidth);
        return !painter.didExceedMaxLines;
      }

      if (fits(span(widget.text, ''))) {
        painter.dispose();
        return Text(widget.text, style: widget.style);
      }
      const more = '... read more';
      final words = widget.text.trim().split(RegExp(r'\s+'));
      var low = 0, high = words.length;
      while (low < high) {
        final mid = (low + high + 1) ~/ 2;
        fits(span(words.take(mid).join(' '), more)) ? low = mid : high = mid - 1;
      }
      painter.dispose();
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _open = !_open),
        child: _open
            ? Text.rich(span(widget.text, '  read less'))
            : low == 0
                ? Text(widget.text, style: widget.style, maxLines: widget.lines, overflow: TextOverflow.ellipsis)
                : Text.rich(span(words.take(low).join(' ').replaceAll(RegExp(r'[.,;:!?]+$'), ''), more)),
      );
    });
  }
}

/// Profile picture. Shows the first letter when there is no picture.
class Avatar extends StatelessWidget {
  final String name;
  final double size;
  final String? image;
  const Avatar(this.name, {super.key, this.size = 42, this.image});
  @override
  Widget build(BuildContext context) {
    final tone = [Tone.good, Tone.info, Tone.warn, Tone.bad][name.codeUnits.fold(0, (a, b) => a + b) % 4];
    final letter = Container(
      width: size,
      height: size,
      color: tone.bg(context.c),
      alignment: Alignment.center,
      child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), textScaler: TextScaler.noScaling, style: context.t.titleMedium?.copyWith(color: tone.fg(context.c), fontWeight: FontWeight.w800, fontSize: size * 0.42)),
    );
    return ExcludeSemantics(
      child: ClipOval(
        child: image == null
            ? letter
            : Image.network(
                Api.avatarUrl(image!),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => letter,
                loadingBuilder: (_, child, progress) => progress == null ? child : letter,
              ),
      ),
    );
  }
}

/// Shows a stored picture. Demo posts use pictures that ship with the app.
class StoredPhoto extends StatelessWidget {
  final String path;
  final double? width, height;
  final BoxFit fit;
  final Alignment alignment;
  const StoredPhoto(this.path, {super.key, this.width, this.height, this.fit = BoxFit.cover, this.alignment = Alignment.topCenter});
  @override
  Widget build(BuildContext context) {
    Widget box(Widget child) => Container(width: width, height: height ?? 200, color: context.c.greenSoft, alignment: Alignment.center, child: child);
    Widget failed(BuildContext _, Object __, StackTrace? ___) => box(const Icon(AppIcons.broken_image_outlined));
    if (path.startsWith('demo/')) {
      return Image.asset('assets/photos/${path.substring(5)}', width: width, height: height, fit: fit, alignment: alignment, errorBuilder: failed);
    }
    return FutureBuilder<String>(
      future: Api.publicPhoto(path),
      builder: (context, snap) => snap.hasData
          ? Image.network(snap.data!, width: width, height: height, fit: fit, alignment: alignment, errorBuilder: failed)
          : box(snap.hasError ? const Icon(AppIcons.broken_image_outlined) : const CircularProgressIndicator(strokeWidth: 2)),
    );
  }
}

// ---------------------------------------------------------------- layout

/// Keeps content readable on tablets and in the browser.
class PageBody extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsets padding;
  const PageBody({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(12, 12, 12, 32)});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final side = box.maxWidth > 720 ? (box.maxWidth - 720) / 2 : 0.0;
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: padding + EdgeInsets.symmetric(horizontal: side),
          children: children,
        );
      });
}

/// Every card: white on the warm page colour, a clear line around it, straight corners.
class Panel extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;
  const Panel({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(16), this.color});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: color ?? context.c.card,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(side: BorderSide(color: color ?? context.c.line)),
          child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final String? note, action;
  final VoidCallback? onAction;
  const SectionTitle(this.text, {super.key, this.note, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(text, style: context.t.titleLarge),
              if (note != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(note!, style: context.t.bodySmall)),
            ]),
          ),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title, body;
  final String? action;
  final VoidCallback? onAction;
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        child: Column(children: [
          Icon(icon, size: 40, color: context.c.green),
          const SizedBox(height: 14),
          Text(title, style: context.t.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(body, style: context.t.bodyMedium?.copyWith(color: context.c.muted), textAlign: TextAlign.center),
          if (action != null) Padding(padding: const EdgeInsets.only(top: 18), child: FilledButton(onPressed: onAction, child: Text(action!))),
        ]),
      );
}

enum Tone { good, warn, bad, info, plain }

extension ToneColors on Tone {
  Color fg(AppColors c) => switch (this) { Tone.good => c.green, Tone.warn => c.amber, Tone.bad => c.red, Tone.info => c.blue, Tone.plain => c.muted };
  Color bg(AppColors c) => switch (this) { Tone.good => c.greenSoft, Tone.warn => c.amberSoft, Tone.bad => c.redSoft, Tone.info => c.blueSoft, Tone.plain => c.bg };
}

class Tag extends StatelessWidget {
  final String text;
  final Tone tone;
  const Tag(this.text, this.tone, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: tone.bg(context.c), borderRadius: BorderRadius.circular(3)),
        child: Text(text, style: context.t.bodySmall?.copyWith(color: tone.fg(context.c), fontWeight: FontWeight.w600)),
      );
}

/// A coloured message box with an optional button.
class Notice extends StatelessWidget {
  final String text;
  final String? title, action;
  final Tone tone;
  final IconData icon;
  final VoidCallback? onAction;
  const Notice(this.text, {super.key, this.title, this.tone = Tone.info, this.icon = AppIcons.info_outline, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => Panel(
        color: tone.bg(context.c),
        padding: const EdgeInsets.all(14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: tone.fg(context.c), size: 21),
          const SizedBox(width: 11),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (title != null) Text(title!, style: context.t.titleMedium),
              Text(text, style: context.t.bodyMedium),
              if (action != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 42)), onPressed: onAction, child: Text(action!)),
                ),
            ]),
          ),
        ]),
      );
}

/// Loads data, shows progress, errors with "Try again", and pull to refresh.
/// Reloads by itself after every change made in the app.
class Loader<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;
  const Loader({super.key, required this.load, required this.builder});
  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _data;
  Object? _error;
  int _version = -1, _request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = context.watch<AppSession>().version;
    if (v != _version) {
      _version = v;
      _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final data = await widget.load();
      if (mounted && request == _request) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && request == _request) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null && _error == null) {
      return const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()));
    }
    if (data == null) {
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(icon: AppIcons.cloud_off_outlined, title: 'Could not load this', body: friendlyError(_error!), action: 'Try again', onAction: () {
            setState(() => _error = null);
            _load();
          }),
        ),
      );
    }
    return RefreshIndicator(onRefresh: _load, child: widget.builder(context, data as T));
  }
}

/// A button that shows progress and cannot be pressed twice.
class BusyButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final Future<void> Function()? onPressed;
  final bool outlined;
  const BusyButton({super.key, required this.label, required this.onPressed, this.icon, this.outlined = false});
  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;
  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = _busy || widget.onPressed == null ? null : _run;
    final child = _busy
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
        : Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (widget.icon != null) ...[Icon(widget.icon, size: 20), const SizedBox(width: 8)],
            Flexible(child: Text(widget.label, textAlign: TextAlign.center)),
          ]);
    return widget.outlined ? OutlinedButton(onPressed: action, child: child) : FilledButton(onPressed: action, child: child);
  }
}

// ---------------------------------------------------------------- picking

class Option<T> {
  final T value;
  final String label;
  final String? note;
  const Option(this.value, this.label, [this.note]);
}

/// A searchable list. Returns the chosen option, or null when closed.
Future<Option<T>?> pickOne<T>(BuildContext context, String title, List<Option<T>> options) => showModalBottomSheet<Option<T>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _Picker<T>(title, options),
    );

class _Picker<T> extends StatefulWidget {
  final String title;
  final List<Option<T>> options;
  const _Picker(this.title, this.options);
  @override
  State<_Picker<T>> createState() => _PickerState<T>();
}

class _PickerState<T> extends State<_Picker<T>> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final list = widget.options.where((o) => '${o.label} ${o.note ?? ''}'.toLowerCase().contains(_q)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), child: Text(widget.title, style: context.t.titleLarge)),
          if (widget.options.length > 8)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(AppIcons.search), hintText: 'Search'),
                onChanged: (v) => setState(() => _q = v.toLowerCase()),
              ),
            ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: list.length,
              itemBuilder: (context, i) => ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: Text(list[i].label, style: context.t.titleMedium),
                subtitle: list[i].note == null ? null : Text(list[i].note!, style: context.t.bodySmall),
                onTap: () => Navigator.pop(context, list[i]),
              ),
            ),
          ),
          if (list.isEmpty) const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 28), child: Text('Nothing matches your search.')),
        ]),
      ),
    );
  }
}

/// Looks like a text field, opens a list or a calendar when tapped.
class SelectField extends StatelessWidget {
  final String label;
  final String? value, helper;
  final IconData icon;
  final VoidCallback onTap;
  const SelectField({super.key, required this.label, required this.value, required this.onTap, this.helper, this.icon = AppIcons.expand_more});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onTap,
            child: InputDecorator(
              isEmpty: value == null,
              decoration: InputDecoration(labelText: label, suffixIcon: Icon(icon), helperText: helper),
              child: value == null ? null : Text(value!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.t.bodyLarge),
            ),
          ),
        ),
      );
}

class Field extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String? hint, helper;
  final int lines;
  final int? maxLength;
  final bool hidden;
  final TextInputType? type;
  final ValueChanged<String>? onChanged;
  const Field(this.label, this.controller,
      {super.key, this.hint, this.helper, this.lines = 1, this.maxLength, this.hidden = false, this.type, this.onChanged});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: controller,
          obscureText: hidden,
          autocorrect: !hidden && type != TextInputType.emailAddress,
          keyboardType: type ?? (lines > 1 ? TextInputType.multiline : null),
          minLines: lines,
          maxLines: hidden ? 1 : (lines == 1 ? 1 : lines + 6),
          maxLength: maxLength,
          onChanged: onChanged,
          decoration: InputDecoration(labelText: label, hintText: hint, helperText: helper, alignLabelWithHint: lines > 1),
        ),
      );
}

Future<DateTime?> pickDate(BuildContext context, {DateTime? initial, DateTime? first, DateTime? last}) {
  final today = dayOnly(DateTime.now());
  return showDatePicker(
    context: context,
    initialDate: initial ?? today,
    firstDate: first ?? today.subtract(const Duration(days: 730)),
    lastDate: last ?? today,
  );
}

/// A filter button that shows its current value.
class FilterButton extends StatelessWidget {
  final String label;
  final String? value;
  final VoidCallback onTap, onClear;
  const FilterButton({super.key, required this.label, required this.value, required this.onTap, required this.onClear});
  @override
  Widget build(BuildContext context) => InputChip(
        label: Text(value ?? label),
        selected: value != null,
        showCheckmark: false,
        avatar: value == null ? const Icon(AppIcons.expand_more, size: 18) : null,
        onPressed: onTap,
        onDeleted: value == null ? null : onClear,
      );
}

// ---------------------------------------------------------------- complaints

(String, Tone) reviewLabel(String s) => switch (s) {
      'approved' => ('Public', Tone.good),
      'rejected' => ('Removed', Tone.bad),
      'hidden' => ('Hidden, being checked', Tone.warn),
      _ => ('Not public, add a picture', Tone.warn),
    };
(String, Tone) departmentLabel(String s) => switch (s) {
      'under_process' => ('Working on it', Tone.info),
      'responded' => ('Replied', Tone.info),
      'closed' => ('Closed', Tone.info),
      _ => ('No reply yet', Tone.warn),
    };
(String, Tone) citizenLabel(String s) => switch (s) {
      'resolved' => ('Resolved', Tone.good),
      'partial' => ('Partly resolved', Tone.warn),
      'not_resolved' => ('Not resolved', Tone.bad),
      _ => ('Not confirmed yet', Tone.plain),
    };

/// The heart of RexolveX: what the department says next to what the citizen says.
class TwoSides extends StatelessWidget {
  final String department, citizen;
  final bool mine;
  const TwoSides({super.key, required this.department, required this.citizen, this.mine = true});
  @override
  Widget build(BuildContext context) {
    Widget side(String who, (String, Tone) v) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            color: v.$2.bg(context.c),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(who, style: context.t.bodySmall),
              Text(v.$1, style: context.t.titleMedium?.copyWith(fontSize: 14.5, color: v.$2 == Tone.plain ? context.c.ink : v.$2.fg(context.c))),
            ]),
          ),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          side('They say', departmentLabel(department)),
          const SizedBox(width: 2),
          side(mine ? 'You say' : 'Citizen says', citizenLabel(citizen)),
        ]),
      ),
    );
  }
}

(String, Tone) clockLabel(Complaint c) {
  if (c.review == 'rejected') return ('Not counted', Tone.plain);
  if (!c.noReply) return ('Reply took ${plural(c.daysOpen, 'day')}', Tone.plain);
  final left = c.daysLeft;
  if (left == null) return ('${plural(c.daysOpen, 'day')} since filing', Tone.plain);
  if (left < 0) return ('${plural(-left, 'day')} overdue', Tone.bad);
  if (left == 0) return ('Reply due today', Tone.warn);
  return ('${plural(left, 'day')} left for a reply', left <= 3 ? Tone.warn : Tone.plain);
}

class ComplaintCard extends StatelessWidget {
  final Complaint complaint;
  final VoidCallback onTap;
  final bool mine;
  const ComplaintCard(this.complaint, {super.key, required this.onTap, this.mine = true});
  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    final review = reviewLabel(complaint.review), clock = clockLabel(complaint);
    return Panel(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(categoryIcon(s.category(complaint.categoryId).icon), color: context.c.green, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(complaint.title, style: context.t.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text('${s.department(complaint.departmentId).shortName}, ${s.city(complaint.cityId).name}', style: context.t.bodySmall),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        TwoSides(department: complaint.departmentStatus, citizen: complaint.citizenStatus, mine: mine),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [Tag(review.$1, review.$2), Tag(clock.$1, clock.$2)]),
      ]),
    );
  }
}

TextStyle urduStyle(BuildContext context, {double size = 17}) =>
    GoogleFonts.notoNastaliqUrdu(textStyle: TextStyle(fontSize: size, height: 2.2, color: context.c.ink));

// ---------------------------------------------------------------- charts

/// Horizontal bars with the number written next to each bar.
class BarList extends StatelessWidget {
  final Map<String, int> values;
  const BarList(this.values, {super.key});
  @override
  Widget build(BuildContext context) {
    final max = values.values.fold(1, (a, b) => a > b ? a : b);
    return Column(children: [
      for (final e in values.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(e.key, style: context.t.bodyMedium)),
              Text('${e.value}', style: context.t.titleMedium?.copyWith(fontSize: 14.5)),
            ]),
            const SizedBox(height: 5),
            Meter(e.value / max),
          ]),
        ),
    ]);
  }
}

class Meter extends StatelessWidget {
  final double value;
  final Color? color;
  const Meter(this.value, {super.key, this.color});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Container(
          height: 8,
          color: context.c.greenSoft,
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(widthFactor: value.clamp(0.0, 1.0).toDouble(), child: Container(color: color ?? context.c.green)),
        ),
      );
}

/// Six months: complaints filed (pale bar) and how many got a reply (dark bar).
class TrendChart extends StatelessWidget {
  final List<MonthPoint> points;
  const TrendChart(this.points, {super.key});
  @override
  Widget build(BuildContext context) {
    final max = points.fold(1, (m, p) => p.total > m ? p.total : m);
    Widget bar(int v, Color color) => Container(
          width: 14,
          height: v == 0 ? 2 : 100 * v / max,
          decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
        );
    Widget key(Color color, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 11, height: 11, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Text(text, style: context.t.bodySmall),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 16, runSpacing: 4, children: [key(context.c.amber, 'Filed'), key(context.c.green, 'Got a reply')]),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final p in points)
          Expanded(
            child: Semantics(
              label: '${monthName(p.month)}: ${p.total} filed, ${p.responded} got a reply',
              child: ExcludeSemantics(
                child: Column(children: [
                  Text('${p.total}', style: context.t.bodySmall),
                  const SizedBox(height: 4),
                  Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    bar(p.total, context.c.amber),
                    const SizedBox(width: 2),
                    bar(p.responded, context.c.green),
                  ]),
                  const SizedBox(height: 6),
                  Text(monthName(p.month), style: context.t.bodySmall),
                ]),
              ),
            ),
          ),
      ]),
    ]);
  }
}

class NumberTile extends StatelessWidget {
  final String value, label;
  final Tone tone;
  const NumberTile(this.value, this.label, {super.key, this.tone = Tone.plain});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value,
            style: context.t.headlineMedium?.copyWith(fontSize: 25, color: tone == Tone.plain ? context.c.ink : tone.fg(context.c))),
        const SizedBox(height: 2),
        Text(label, style: context.t.bodySmall),
      ]);
}

/// Numbers in even columns inside one panel.
class NumberGrid extends StatelessWidget {
  final List<NumberTile> tiles;
  final int columns;
  const NumberGrid(this.tiles, {super.key, this.columns = 3});
  @override
  Widget build(BuildContext context) => Panel(
        child: LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 12,
            runSpacing: 18,
            children: [for (final t in tiles) SizedBox(width: ((box.maxWidth - 12 * (columns - 1)) / columns).floorToDouble(), child: t)],
          ),
        ),
      );
}

String percent(double v) => '${(v * 100).round()}%';
