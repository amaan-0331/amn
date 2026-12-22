import 'package:amn_ui/amn_ui.dart';
import 'package:amn_widgets/amn_widgets.dart';
import 'package:flutter/services.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'timetable.dart';

/// Minutes from adhan to iqamah. Keep in step with PrayerTimetable.IQAMAH_WAIT in Kotlin.
const _iqamahWait = {Prayer.fajr: 25, Prayer.dhuhr: 20, Prayer.asr: 20, Prayer.maghrib: 6, Prayer.isha: 20};

/// The longest lead, in minutes; AlertSettings.MAX_LEAD in Kotlin.
const _maxLead = 180;

/// The settings being edited, saved as they change, shared by the pages below.
class _Alerts extends ChangeNotifier {
  _Alerts(AlertsState s)
      : settings = s.settings,
        clips = s.clips,
        names = {...s.names},
        allowed = s.allowed,
        background = s.background;

  AlertSettings settings;
  final List<AlertSound> clips;
  final Map<String, String> names;
  bool allowed;
  bool background;

  void update(AlertSettings s) {
    settings = s;
    notifyListeners();
    AlertsBridge.save(s);
  }

  PrayerAlertSettings of(Prayer p) => settings.prayers[p.name]!;

  void setPrayer(Prayer p, PrayerAlertSettings v) => update(settings.copyWith(prayers: {...settings.prayers, p.name: v}));

  /// Gives every prayer [p]'s alerts. An iqamah reminder longer than a prayer's wait is cut to fit it.
  void copyToAll(Prayer p) {
    final v = of(p);
    update(settings.copyWith(prayers: {
      for (final e in _iqamahWait.entries) e.key.name: v.copyWith(iqamah: () => v.iqamah?.clamp(0, e.value - 1)),
    }));
  }

  String soundName(String id) => clips.where((c) => c.id == id).firstOrNull?.name ?? names[id] ?? 'Phone sound';

  Future<void> recheck() async {
    final s = await AlertsBridge.load();
    allowed = s.allowed;
    background = s.background;
    notifyListeners();
  }
}

/// "10 min before · at adhan · iqamah", or "Off".
String alertSummary(PrayerAlertSettings s) => s.isOff
    ? 'Off'
    : [
        if (s.early != null) '${s.early} min before',
        if (s.atTime) 'at adhan',
        if (s.iqamah != null) s.iqamah == 0 ? 'at iqamah' : '${s.iqamah} min before iqamah',
      ].join(' · ');

/// Which prayers to be reminded of, when, and with what sound. The prayer page opens it with the
/// sky muted, and the pages it opens sit on top, so they need no mute of their own.
class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key});

  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> with WidgetsBindingObserver {
  _Alerts? _alerts;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AlertsBridge.load().then((s) {
      if (mounted) setState(() => _alerts = _Alerts(s));
    });
  }

  // Back from Android's settings: what it allows may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _alerts?.recheck();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alerts?.dispose();
    super.dispose();
  }

  Future<void> _enable(_Alerts a, bool on) async {
    a.update(a.settings.copyWith(enabled: on));
    if (!on || a.allowed) return;
    await AlertsBridge.askNotifications();
    if (mounted) await a.recheck();
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final a = _alerts;
    return Scaffold(
      appBar: AppBar(flexibleSpace: const GlassBar(), title: const PageTitle('Prayer alerts')),
      body: a == null
          ? const Center(child: CircularProgressIndicator())
          : ListenableBuilder(listenable: a, builder: (context, _) => _body(context, a)),
    );
  }

  Widget _body(BuildContext context, _Alerts a) {
    final s = a.settings;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
      children: [
        GroupCard(children: [
          SwitchListTile(
            title: const Text('Prayer alerts'),
            subtitle: const Text('A short reminder for each prayer'),
            value: s.enabled,
            onChanged: (v) => _enable(a, v),
          ),
          if (s.enabled && !a.allowed)
            ListTile(
              leading: Icon(FluentIcons.warning_24_regular, color: Theme.of(context).colorScheme.error),
              title: const Text('Notifications are off for AMN'),
              subtitle: const Text('Alerts can’t show until they’re allowed'),
              trailing: const TextButton(onPressed: AlertsBridge.openNotificationSettings, child: Text('Allow')),
            ),
          if (s.enabled && !a.background)
            const ListTile(
              leading: Icon(FluentIcons.battery_warning_24_regular),
              title: Text('Battery limits are on'),
              subtitle: Text('The phone may hold alerts back'),
              trailing: TextButton(onPressed: AlertsBridge.allowBackground, child: Text('Remove')),
            ),
        ]),
        if (s.enabled) ...[
          const SectionLabel('Prayers'),
          GroupCard(children: [
            for (final p in _iqamahWait.keys)
              ListTile(
                title: Text(p.label),
                subtitle: Text(alertSummary(a.of(p))),
                trailing: const Icon(FluentIcons.chevron_right_20_regular),
                onTap: () => _open(_PrayerAlertPage(alerts: a, prayer: p)),
              ),
            ListTile(
              title: const Text('Jumu’ah'),
              subtitle: Text(s.jumuah == null ? 'Off' : '${s.jumuah} min before, on Fridays'),
              trailing: const Icon(FluentIcons.chevron_right_20_regular),
              onTap: () => _open(_JumuahAlertPage(alerts: a)),
            ),
          ]),
          const SectionLabel('Sound'),
          GroupCard(children: [
            SwitchListTile(
              title: const Text('Sound in silent mode'),
              subtitle: const Text('Plays at the alarm volume, even when the phone is silenced'),
              value: s.loud,
              onChanged: (v) => a.update(s.copyWith(loud: v)),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 20, 8, 0),
            child: Text(
              'The next alert is set as an alarm so it’s never late. Android shows its alarm icon in the status bar while one is set.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AmnGlass.of(context).sub, height: 1.4),
            ),
          ),
        ],
      ],
    );
  }
}

/// One prayer: before it, at its time, before its iqamah, and the sounds.
class _PrayerAlertPage extends StatelessWidget {
  const _PrayerAlertPage({required this.alerts, required this.prayer});

  final _Alerts alerts;
  final Prayer prayer;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(flexibleSpace: const GlassBar(), title: PageTitle(prayer.label)),
        body: ListenableBuilder(listenable: alerts, builder: (context, _) => _body(context)),
      );

  Widget _body(BuildContext context) {
    final s = alerts.of(prayer);
    final wait = _iqamahWait[prayer]!;
    void set(PrayerAlertSettings v) => alerts.setPrayer(prayer, v);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
      children: [
        GroupCard(children: [
          SwitchListTile(title: const Text('At adhan'), value: s.atTime, onChanged: (v) => set(s.copyWith(atTime: v))),
          _SoundTile(alerts: alerts, sound: s.sound, onChanged: (v) => set(s.copyWith(sound: v))),
        ]),
        const SectionLabel('Before adhan'),
        _LeadCard(options: const [5, 10, 15, 20, 30], value: s.early, min: 1, max: _maxLead, onChanged: (v) => set(s.copyWith(early: () => v))),
        const SectionLabel('Before iqamah'),
        _LeadCard(
          options: [for (final m in const [0, 3, 5, 10, 15]) if (m < wait) m],
          value: s.iqamah,
          min: 0,
          max: wait - 1,
          note: [
            'Iqamah is $wait min after the adhan',
            if (prayer == Prayer.dhuhr) 'Fridays follow the Jumu’ah alert instead',
          ].join(' · '),
          onChanged: (v) => set(s.copyWith(iqamah: () => v)),
        ),
        const SectionLabel('Reminder sound'),
        GroupCard(children: [
          _SoundTile(alerts: alerts, sound: s.reminderSound, onChanged: (v) => set(s.copyWith(reminderSound: v))),
        ]),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: alerts.allowed ? () => AlertsBridge.test(prayer.name) : null,
              icon: const Icon(FluentIcons.alert_24_regular, size: 20),
              label: const Text('Try it now'),
            ),
            TextButton.icon(
              onPressed: () {
                alerts.copyToAll(prayer);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Every prayer now has ${prayer.label}’s alerts')));
              },
              icon: const Icon(FluentIcons.copy_24_regular, size: 20),
              label: const Text('Use for every prayer'),
            ),
          ],
        ),
      ],
    );
  }
}

class _JumuahAlertPage extends StatelessWidget {
  const _JumuahAlertPage({required this.alerts});

  final _Alerts alerts;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(flexibleSpace: const GlassBar(), title: const PageTitle('Jumu’ah')),
        body: ListenableBuilder(
          listenable: alerts,
          builder: (context, _) {
            final s = alerts.settings;
            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
              children: [
                const SectionLabel('Before Jumu’ah'),
                _LeadCard(
                  options: const [15, 30, 45, 60],
                  value: s.jumuah,
                  min: 0,
                  max: _maxLead,
                  note: 'The sermon starts at 12:45 PM across the UAE',
                  onChanged: (v) => alerts.update(s.copyWith(jumuah: () => v)),
                ),
                const SectionLabel('Sound'),
                GroupCard(children: [
                  _SoundTile(alerts: alerts, sound: s.jumuahSound, onChanged: (v) => alerts.update(s.copyWith(jumuahSound: v))),
                ]),
              ],
            );
          },
        ),
      );
}

/// Off, a few common leads, or any number of minutes.
class _LeadCard extends StatelessWidget {
  const _LeadCard({required this.options, required this.value, required this.min, required this.max, this.note, required this.onChanged});

  final List<int> options;
  final int? value;
  final int min;
  final int max;
  final String? note;
  final ValueChanged<int?> onChanged;

  Future<void> _custom(BuildContext context) async {
    final v = await showDialog<int>(context: context, builder: (_) => _MinutesDialog(initial: value, min: min, max: max));
    if (v != null) onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final custom = value != null && !options.contains(value);
    String label(int m) => m == 0 ? 'On time' : '$m min';
    return GroupCard(children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(label: const Text('Off'), showCheckmark: false, selected: value == null, onSelected: (_) => onChanged(null)),
                for (final m in options)
                  ChoiceChip(label: Text(label(m)), showCheckmark: false, selected: value == m, onSelected: (_) => onChanged(m)),
                ChoiceChip(label: Text(custom ? label(value!) : 'Custom'), showCheckmark: false, selected: custom, onSelected: (_) => _custom(context)),
              ],
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(note!, style: TextStyle(fontSize: 12, color: AmnGlass.of(context).sub)),
              ),
          ],
        ),
      ),
    ]);
  }
}

class _MinutesDialog extends StatefulWidget {
  const _MinutesDialog({required this.initial, required this.min, required this.max});

  final int? initial;
  final int min;
  final int max;

  @override
  State<_MinutesDialog> createState() => _MinutesDialogState();
}

class _MinutesDialogState extends State<_MinutesDialog> {
  late final _text = TextEditingController(text: widget.initial?.toString() ?? '');

  int? get _value {
    final v = int.tryParse(_text.text);
    return v != null && v >= widget.min && v <= widget.max ? v : null;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Minutes before'),
        content: TextField(
          controller: _text,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(helperText: '${widget.min} to ${widget.max}'),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (_value != null) Navigator.of(context).pop(_value);
          },
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          TextButton(onPressed: _value == null ? null : () => Navigator.of(context).pop(_value), child: const Text('Set')),
        ],
      );
}

/// The chosen sound; a tap opens the list.
class _SoundTile extends StatelessWidget {
  const _SoundTile({required this.alerts, required this.sound, required this.onChanged});

  final _Alerts alerts;
  final String sound;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(FluentIcons.speaker_2_24_regular),
        title: const Text('Sound'),
        subtitle: Text(alerts.soundName(sound)),
        trailing: const Icon(FluentIcons.chevron_right_20_regular),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => _SoundPage(alerts: alerts, initial: sound, onChanged: onChanged),
        )),
      );
}

/// Picks a sound, playing each as it's tapped.
class _SoundPage extends StatefulWidget {
  const _SoundPage({required this.alerts, required this.initial, required this.onChanged});

  final _Alerts alerts;
  final String initial;
  final ValueChanged<String> onChanged;

  @override
  State<_SoundPage> createState() => _SoundPageState();
}

class _SoundPageState extends State<_SoundPage> {
  late String _sound = widget.initial;

  void _pick(String id) {
    setState(() => _sound = id);
    widget.onChanged(id);
    AlertsBridge.play(id, loud: widget.alerts.settings.loud);
  }

  Future<void> _fromPhone() async {
    await AlertsBridge.stop();
    final s = await AlertsBridge.pickSound(_sound);
    if (s == null || !mounted) return;
    widget.alerts.names[s.id] = s.name;
    setState(() => _sound = s.id);
    widget.onChanged(s.id);
  }

  @override
  void dispose() {
    AlertsBridge.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final check = Icon(FluentIcons.checkmark_24_regular, color: Theme.of(context).colorScheme.primary);
    final phone = _sound.startsWith('uri:');
    Widget row(AlertSound s) => ListTile(title: Text(s.name), trailing: s.id == _sound ? check : null, onTap: () => _pick(s.id));
    return Scaffold(
      appBar: AppBar(flexibleSpace: const GlassBar(), title: const PageTitle('Sound')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
        children: [
          const SectionLabel('Nature'),
          GroupCard(children: [for (final c in widget.alerts.clips) row(c)]),
          const SectionLabel('No sound'),
          GroupCard(children: [row(AlertSound.vibrate), row(AlertSound.silent)]),
          const SectionLabel('This phone'),
          GroupCard(children: [
            ListTile(
              title: const Text('Phone sounds'),
              subtitle: Text(phone ? widget.alerts.soundName(_sound) : 'Notification and alarm sounds · many are musical'),
              trailing: phone ? check : const Icon(FluentIcons.chevron_right_20_regular),
              onTap: _fromPhone,
            ),
          ]),
        ],
      ),
    );
  }
}
