import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../state/store_info_notifier.dart';

/// What the Store ID lookup found so far.
enum MerchantLookupStatus { idle, searching, found, notFound }

/// Watches [storeIdCtrl]; once the user stops typing it asks Cartivo for the
/// merchant name and fills [nameCtrl] (and [terminalNameCtrl] when given) —
/// but only while those fields are empty or still hold a name this lookup
/// wrote, so anything the user typed themselves is never overwritten.
///
/// Cartivo only exposes the merchant name; address and TIN stay manual.
ValueNotifier<MerchantLookupStatus> useMerchantNameLookup(
  WidgetRef ref, {
  required TextEditingController storeIdCtrl,
  required TextEditingController nameCtrl,
  TextEditingController? terminalNameCtrl,
  Duration delay = const Duration(milliseconds: 700),
}) {
  final status = useState(MerchantLookupStatus.idle);

  useEffect(() {
    Timer? timer;
    var token = 0;
    String? autoName; // the name this hook last wrote
    var lastLooked = storeIdCtrl.text.trim();

    bool mayReplace(TextEditingController c) {
      final text = c.text.trim();
      return text.isEmpty || text == autoName;
    }

    void onChanged() {
      final id = storeIdCtrl.text.trim();
      if (id == lastLooked) return;
      lastLooked = id;
      timer?.cancel();
      final mine = ++token;
      if (id.isEmpty) {
        status.value = MerchantLookupStatus.idle;
        return;
      }
      status.value = MerchantLookupStatus.searching;
      timer = Timer(delay, () async {
        final name = await ref.read(storeInfoProvider.notifier).lookupMerchantName(id);
        if (mine != token) return; // the user kept typing
        if (name == null) {
          status.value = MerchantLookupStatus.notFound;
          return;
        }
        if (mayReplace(nameCtrl)) nameCtrl.text = name;
        if (terminalNameCtrl != null && mayReplace(terminalNameCtrl)) {
          terminalNameCtrl.text = name;
        }
        autoName = name;
        status.value = MerchantLookupStatus.found;
      });
    }

    storeIdCtrl.addListener(onChanged);
    return () {
      storeIdCtrl.removeListener(onChanged);
      timer?.cancel();
    };
  }, [storeIdCtrl, nameCtrl, terminalNameCtrl]);

  return status;
}

/// Helper line shown under the Store ID field for [status].
String storeIdHelperText(MerchantLookupStatus status, String fallback) =>
    switch (status) {
      MerchantLookupStatus.idle => fallback,
      MerchantLookupStatus.searching => 'Looking up your store...',
      MerchantLookupStatus.found => 'Store found - name filled in from Cartivo.',
      MerchantLookupStatus.notFound =>
        "Couldn't find this Store ID (or no connection). Check it, or fill the details in yourself.",
    };
