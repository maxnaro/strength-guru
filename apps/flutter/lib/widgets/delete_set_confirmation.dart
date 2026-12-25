import 'package:flutter/widgets.dart';

import '../theme/sg_atoms.dart';

Future<bool> confirmSetDeletion(BuildContext context, int setIndex) async =>
    await showSGConfirmation(
      context,
      title: 'Delete saved set ${setIndex + 1}?',
      confirmLabel: 'Delete set',
    ) ??
    false;
