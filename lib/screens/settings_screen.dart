import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../app_strings.dart';
import '../core/draft_store.dart';
import '../core/export_service.dart';
import '../core/models.dart';
import '../core/platform_bridge.dart';
import '../core/settings.dart';
import 'export_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({required this.settings, this.renewalOnly = false, super.key});
  final AppSettings settings;
  final bool renewalOnly;
  static const _renewalShortcut = 'Renew Scan & Open';

  Future<void> _renewOnMac(BuildContext context) async {
    final url = Uri(
      scheme: 'shortcuts',
      host: 'run-shortcut',
      query: 'name=${Uri.encodeComponent(_renewalShortcut)}',
    );
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } on PlatformException {
      // Show the setup steps if Shortcuts could not be opened.
    }
    if (context.mounted) _showRenewalSetup(context);
  }

  List<Widget> _renewalControls(BuildContext context) {
    final s = S.of(context);
    return [
      const _AppExpiration(),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.sync),
        title: Text(s.t('Renew on Mac', 'ต่ออายุผ่าน Mac')),
        subtitle: Text(s.t('Request renewal using Shortcuts', 'ขอต่ออายุผ่านแอปคำสั่งลัด')),
        onTap: () => _renewOnMac(context),
        trailing: IconButton(
          tooltip: s.t('Renewal setup', 'ตั้งค่าการต่ออายุ'),
          icon: const Icon(Icons.info_outline),
          onPressed: () => _showRenewalSetup(context),
        ),
      ),
    ];
  }

  void _showRenewalSetup(BuildContext context) {
    final s = S.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t('Set up renewal from iPhone', 'ตั้งค่าการต่ออายุจาก iPhone')),
        content: Text(s.t(
          'In Shortcuts, create “$_renewalShortcut” with a Run Script over SSH action. '
          'Point it at your Mac and run scripts/renew-ios.sh --request from your project folder. '
          'Keep hourly renewal enabled on the Mac.',
          'ในแอปคำสั่งลัด ให้สร้าง “$_renewalShortcut” โดยใช้การทำงานเรียกใช้สคริปต์ผ่าน SSH '
          'เชื่อมต่อกับ Mac แล้วเรียกใช้ scripts/renew-ios.sh --request จากโฟลเดอร์โปรเจกต์ '
          'เปิดการต่ออายุรายชั่วโมงบน Mac ไว้',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(MaterialLocalizations.of(dialogContext).closeButtonLabel),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async => await showDialog<bool>(context: context, builder: (c) => AlertDialog(
    title: Text(title), content: Text(body),
    actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(MaterialLocalizations.of(c).cancelButtonLabel)), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action))])) == true;

  @override Widget build(BuildContext context) {
    final s = S.of(context);
    if (renewalOnly) {
      return Scaffold(
        appBar: AppBar(title: Text(s.t('App renewal', 'การต่ออายุแอป'))),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: _renewalControls(context),
        ),
      );
    }
    Widget header(String text) => Padding(padding: const EdgeInsets.only(top: 28, bottom: 8), child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleLarge)));
    return Scaffold(appBar: AppBar(title: Text(s.t('Settings', 'การตั้งค่า'))), body: ListenableBuilder(listenable: settings, builder: (context, _) {
      final d = settings.exportDefaults;
      return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
        header(s.t('Appearance', 'การแสดงผล')),
        DropdownButtonFormField<String>(initialValue: settings.locale?.languageCode ?? 'system', decoration: InputDecoration(labelText: s.t('Language', 'ภาษา')),
          items: [DropdownMenuItem(value: 'system', child: Text(s.t('Device language', 'ตามภาษาของอุปกรณ์'))), const DropdownMenuItem(value: 'en', child: Text('English')), const DropdownMenuItem(value: 'th', child: Text('ไทย'))],
          onChanged: (v) => settings.setLocale(v == 'system' ? null : Locale(v!))),
        const SizedBox(height: 16),
        DropdownButtonFormField<ThemeMode>(initialValue: settings.themeMode, decoration: InputDecoration(labelText: s.t('Theme', 'ธีม')),
          items: ThemeMode.values.map((v) => DropdownMenuItem(value: v, child: Text(switch (v) { ThemeMode.system => s.t('Device setting', 'ตามอุปกรณ์'), ThemeMode.light => s.t('Light', 'สว่าง'), ThemeMode.dark => s.t('Dark', 'มืด') }))).toList(),
          onChanged: (v) => settings.setTheme(v!)),

        header(s.t('Default export', 'ค่าเริ่มต้นการส่งออก')),
        DropdownButtonFormField<ExportFormat>(initialValue: d.format, decoration: InputDecoration(labelText: s.t('File type', 'ชนิดไฟล์')),
          items: ExportFormat.values.map((v) => DropdownMenuItem(value: v, child: Text(v.name.toUpperCase()))).toList(), onChanged: (v) => settings.setExportDefaults(d.copyWith(format: v))),
        const SizedBox(height: 16),
        DropdownButtonFormField<PageSize>(initialValue: d.pageSize, decoration: InputDecoration(labelText: s.t('PDF page size', 'ขนาดหน้า PDF')),
          items: PageSize.values.map((v) => DropdownMenuItem(value: v, child: Text(pageSizeLabel(s, v)))).toList(), onChanged: (v) => settings.setExportDefaults(d.copyWith(pageSize: v))),
        const SizedBox(height: 16),
        DropdownButtonFormField<OutputResolution>(initialValue: d.resolution, decoration: InputDecoration(labelText: s.t('Image resolution', 'ความละเอียดภาพ')),
          items: OutputResolution.values.map((v) => DropdownMenuItem(value: v, child: Text(resolutionLabel(s, v)))).toList(), onChanged: (v) => settings.setExportDefaults(d.copyWith(resolution: v))),
        const SizedBox(height: 16),
        DropdownButtonFormField<int>(initialValue: d.dpi, decoration: InputDecoration(labelText: s.t('PDF resolution', 'ความละเอียด PDF')),
          items: const [150, 200, 300].map((v) => DropdownMenuItem(value: v, child: Text('$v DPI'))).toList(), onChanged: (v) => settings.setExportDefaults(d.copyWith(dpi: v))),
        TextButton(onPressed: () => settings.setExportDefaults(const ExportOptions()), child: Text(s.t('Restore defaults (PDF, A4, Standard)', 'คืนค่าเริ่มต้น (PDF, A4, มาตรฐาน)'))),

        if (defaultTargetPlatform == TargetPlatform.iOS) ...[
          header(s.t('App renewal', 'การต่ออายุแอป')),
          ..._renewalControls(context),
        ],
        header(s.t('Your data', 'ข้อมูลของคุณ')),
        ListTile(contentPadding: EdgeInsets.zero, minTileHeight: 56, leading: const Icon(Icons.cleaning_services_outlined), title: Text(s.t('Clear temporary files', 'ล้างไฟล์ชั่วคราว')),
          subtitle: Text(s.t('Removes generated exports and previews. Your documents are kept.', 'ลบไฟล์ส่งออกและภาพตัวอย่างที่สร้างไว้ เอกสารของคุณจะยังอยู่')),
          onTap: () async { await ExportService.clearTemporaryFiles(); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('Temporary files cleared', 'ล้างไฟล์ชั่วคราวแล้ว')))); }),
        ListTile(contentPadding: EdgeInsets.zero, minTileHeight: 56, leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error), title: Text(s.t('Delete all documents', 'ลบเอกสารทั้งหมด')),
          subtitle: Text(s.t('Deletes every document and its original photos from this device.', 'ลบเอกสารทั้งหมดและภาพต้นฉบับออกจากอุปกรณ์นี้')),
          onTap: () async {
            if (!await _confirm(context, s.t('Delete all documents?', 'ลบเอกสารทั้งหมดหรือไม่'), s.t('This cannot be undone. Files you already saved elsewhere are not affected.', 'ไม่สามารถย้อนกลับได้ ไฟล์ที่บันทึกไว้ที่อื่นแล้วจะไม่ได้รับผลกระทบ'), s.t('Delete', 'ลบ'))) return;
            final store = DraftStore(); for (final draft in await store.loadAll()) { await store.delete(draft.id); }
            await ExportService.clearTemporaryFiles();
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('All documents deleted', 'ลบเอกสารทั้งหมดแล้ว'))));
          }),

      ]);
    }));
  }
}

class _AppExpiration extends StatefulWidget {
  const _AppExpiration();

  @override
  State<_AppExpiration> createState() => _AppExpirationState();
}

class _AppExpirationState extends State<_AppExpiration> {
  final _platform = PlatformBridge();
  late final Future<DateTime?> _expiration = _platform.getProvisioningExpiration();
  late Future<bool> _reminderEnabled = _platform.getExpiryReminderEnabled();
  bool _savingReminder = false;

  Future<void> _setReminder(bool enabled) async {
    final s = S.of(context);
    setState(() => _savingReminder = true);
    try {
      final scheduled = await _platform.setExpiryReminder(
        enabled,
        'Scan & Open',
        s.t('Your app expires soon. Tap to open renewal settings.',
            'แอปใกล้หมดอายุ แตะเพื่อเปิดการตั้งค่าการต่ออายุ'),
      );
      if (!mounted) return;
      setState(() { _reminderEnabled = Future.value(scheduled); });
      if (enabled && !scheduled) {
        _showReminderMessage(s.t(
          'Allow Scan & Open notifications in iPhone Settings, then try again.',
          'อนุญาตการแจ้งเตือนของ Scan & Open ในการตั้งค่า iPhone แล้วลองอีกครั้ง',
        ));
      }
    } on PlatformException {
      if (mounted) {
        _showReminderMessage(s.t(
          'Could not schedule the expiration reminder. Try again.',
          'ตั้งการแจ้งเตือนวันหมดอายุไม่ได้ โปรดลองอีกครั้ง',
        ));
      }
    } finally {
      if (mounted) setState(() => _savingReminder = false);
    }
  }

  void _showReminderMessage(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => FutureBuilder<DateTime?>(
    future: _expiration,
    builder: (context, snapshot) {
      final expiration = snapshot.data;
      if (expiration == null) return const SizedBox.shrink();
      final localizations = MaterialLocalizations.of(context);
      final date = localizations.formatFullDate(expiration);
      final time = localizations.formatTimeOfDay(
        TimeOfDay.fromDateTime(expiration),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );
      final s = S.of(context);
      return Column(children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: Text(s.t('App expires', 'แอปหมดอายุ')),
          subtitle: Text('$date · $time'),
        ),
        FutureBuilder<bool>(
          future: _reminderEnabled,
          builder: (context, state) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.notifications_outlined),
            title: Text(s.t('Expiration reminder', 'เตือนวันหมดอายุ')),
            subtitle: Text(s.t('3 days before expiration', '3 วันก่อนหมดอายุ')),
            value: state.data ?? false,
            onChanged: _savingReminder || state.connectionState == ConnectionState.waiting
                ? null
                : _setReminder,
          ),
        ),
      ]);
    },
  );
}
