import 'package:flutter/widgets.dart';

/// Root navigator key, shared with the router so app-wide dialogs (such as the
/// update prompt) can be shown from outside the widget tree under a route.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
