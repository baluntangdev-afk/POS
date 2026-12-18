import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// App bar action that saves a report as CSV to Downloads. [onExport] returns
/// the saved file name; null disables the button.
class ExportCsvButton extends HookWidget {
  const ExportCsvButton({super.key, required this.onExport});

  final Future<String> Function()? onExport;

  @override
  Widget build(BuildContext context) {
    final busy = useState(false);
    final export = onExport;

    return IconButton(
      tooltip: 'Export CSV',
      icon: busy.value
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.file_download_outlined),
      onPressed: export == null || busy.value
          ? null
          : () async {
              busy.value = true;
              final messenger = ScaffoldMessenger.of(context);
              try {
                final filename = await export();
                messenger.showSnackBar(
                  SnackBar(content: Text('Saved to Downloads/POS Backups/$filename')),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(content: Text('Export failed: $e')),
                );
              } finally {
                if (context.mounted) busy.value = false;
              }
            },
    );
  }
}
