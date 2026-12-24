/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/youtube/engine_repair.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/custom_bar.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

const _creator = 'Dayan';
const contactEmail = 'dayan09012006@gmail.com';

/// Opens the mail app, or copies the address when there is none.
Future<void> _contact(BuildContext context) async {
  try {
    await launchURL(
      Uri(scheme: 'mailto', path: contactEmail, query: 'subject=Dayan%20app'),
    );
  } catch (_) {
    await Clipboard.setData(const ClipboardData(text: contactEmail));
    if (context.mounted) showToast(context, context.l10n!.emailCopied);
  }
}

Future<void> _checkForRepair(BuildContext context) async {
  final l10n = context.l10n!;
  final result = await engineRepair.repairNow();
  if (!context.mounted) return;
  showToast(context, switch (result) {
    RepairResult.repaired => l10n.repairDone,
    RepairResult.upToDate => l10n.repairUpToDate,
    RepairResult.unreachable => l10n.repairUnreachable,
  });
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n!.about)),
      body: SingleChildScrollView(
        padding: commonSingleChildScrollViewPadding,
        child: Column(
          children: <Widget>[
            const SizedBox(height: 14),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Dayan',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 36,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Outfit',
                      letterSpacing: -1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 40,
                    height: 3,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Text(
                      'v$appVersion',
                      style: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSecondaryContainer,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              context.l10n!.madeBy(_creator),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n!.contactInvitation,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            CustomBar(
              context.l10n!.contactMe,
              FluentIcons.mail_24_regular,
              description: contactEmail,
              borderRadius: commonCustomBarRadiusFirst,
              onTap: () => _contact(context),
            ),
            CustomBar(
              context.l10n!.checkForRepair,
              FluentIcons.wrench_24_regular,
              description: context.l10n!.checkForRepairDescription,
              onTap: () => _checkForRepair(context),
            ),
            CustomBar(
              context.l10n!.licenceAndCredits,
              FluentIcons.document_text_24_regular,
              borderRadius: commonCustomBarRadiusLast,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const LicencePage()),
              ),
            ),
            const MiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }
}

/// Who the app builds on, and what others may do with it. The GPL requires
/// this page: keep the credit to Musify and the way to it.
class LicencePage extends StatelessWidget {
  const LicencePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n!.licenceAndCredits)),
    body: SingleChildScrollView(
      padding: commonSingleChildScrollViewPadding,
      child: Column(
        children: [
          const SizedBox(height: 14),
          Text(
            context.l10n!.licenceNotice(_creator),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),
          CustomBar(
            context.l10n!.readLicence,
            FluentIcons.document_text_24_regular,
            borderRadius: commonCustomBarRadiusFirst,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const _LicenceDialog(),
            ),
          ),
          CustomBar(
            context.l10n!.musifySourceCode,
            FluentIcons.code_24_regular,
            description: 'github.com/gokadzev/Musify',
            onTap: () =>
                launchURL(Uri.parse('https://github.com/gokadzev/Musify')),
          ),
          CustomBar(
            context.l10n!.licenses,
            FluentIcons.library_24_regular,
            borderRadius: commonCustomBarRadiusLast,
            onTap: () => context.push('/settings/license'),
          ),
          const MiniPlayerBottomSpace(),
        ],
      ),
    ),
  );
}

/// The full text of the GPL, which travels with the app.
class _LicenceDialog extends StatelessWidget {
  const _LicenceDialog();

  static final _text = rootBundle.loadString('LICENSE');

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    child: Scaffold(
      appBar: AppBar(title: const Text('GPL-3.0')),
      body: FutureBuilder<String>(
        future: _text,
        builder: (context, snapshot) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Text(
            snapshot.data ?? '',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ),
    ),
  );
}
