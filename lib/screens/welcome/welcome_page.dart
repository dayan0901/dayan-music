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

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/appearance_service.dart';
import 'package:musify/services/profile_service.dart';
import 'package:musify/theme/skins.dart';
import 'package:musify/utilities/tv.dart';
import 'package:musify/widgets/skins/moving_glow.dart';
import 'package:musify/widgets/skins/skin_preview.dart';
import 'package:musify/widgets/tv/remote_tap.dart';

/// Shows the welcome pages once, on top of everything.
Future<void> showWelcome(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 500),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        pageBuilder: (_, _, _) => const WelcomePage(),
      ),
    );

/// Asks for a name, an age and whether the user is a boy or a girl, to choose
/// a look and to hide explicit songs from children. Everything can be skipped.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  static const _pages = 3;

  final _pageController = PageController();
  late final _name = TextEditingController(text: userProfile.value?.name);
  final _age = TextEditingController();
  final _ageFocus = FocusNode();
  int _page = 0;
  Gender? _gender;

  /// A look the user chose earlier is not changed without asking.
  final bool _mayChangeLook = Hive.box('settings').get('skin') == null;

  @override
  void dispose() {
    _pageController.dispose();
    _name.dispose();
    _age.dispose();
    _ageFocus.dispose();
    super.dispose();
  }

  int? get _enteredAge {
    final age = int.tryParse(_age.text.trim());
    return age != null && age >= 3 && age <= 120 ? age : null;
  }

  bool get _canContinue => switch (_page) {
    0 => _name.text.trim().isNotEmpty,
    1 => _enteredAge != null,
    _ => _gender != null,
  };

  void _next() {
    unawaited(HapticFeedback.lightImpact());
    if (_page == _pages - 1) {
      unawaited(_finish());
      return;
    }
    FocusScope.of(context).unfocus();
    unawaited(
      _pageController.nextPage(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Future<void> _finish() async {
    final age = _enteredAge;
    await saveProfile(
      Profile(
        name: _name.text.trim(),
        birthYear: age == null ? null : DateTime.now().year - age,
        gender: _gender,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  void _chooseGender(Gender gender) {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _gender = gender);
    // The whole page changes its look at once, which shows what it does.
    if (_mayChangeLook) {
      selectSkin(gender == Gender.girl ? AppSkin.nimi : AppSkin.dayan);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final colors = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_page == 0) {
          unawaited(_finish());
        } else {
          unawaited(
            _pageController.previousPage(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      },
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            const MovingGlow(),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 12, 0),
                    child: Row(
                      children: [
                        for (var i = 0; i < _pages; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            margin: const EdgeInsets.only(right: 6),
                            width: i == _page ? 26 : 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: i <= _page
                                  ? colors.primary
                                  : colors.outlineVariant,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        const Spacer(),
                        TextButton(
                          onPressed: _finish,
                          child: Text(l10n.skipAll),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (page) {
                        setState(() => _page = page);
                        if (page == 1) _ageFocus.requestFocus();
                      },
                      children: [
                        _buildQuestion(
                          title: l10n.welcomeName,
                          note: l10n.welcomeNameNote,
                          child: _field(
                            _name,
                            hint: l10n.yourName,
                            maxLength: 30,
                          ),
                        ),
                        _buildQuestion(
                          title: l10n.welcomeAge(_name.text.trim()),
                          note: l10n.welcomeAgeNote,
                          child: _field(
                            _age,
                            hint: l10n.age,
                            maxLength: 3,
                            focusNode: _ageFocus,
                            isNumber: true,
                          ),
                        ),
                        _buildQuestion(
                          title: l10n.welcomeGender,
                          note: l10n.welcomeGenderNote,
                          child: Row(
                            children: [
                              for (final (gender, label, skin) in [
                                (Gender.boy, l10n.boy, AppSkin.dayan),
                                (Gender.girl, l10n.girl, AppSkin.nimi),
                              ])
                                Expanded(
                                  child: _GenderCard(
                                    label: label,
                                    skin: skin,
                                    isSelected: _gender == gender,
                                    onTap: () => _chooseGender(gender),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                    child: SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        onPressed: _canContinue ? _next : null,
                        child: Text(
                          _page == _pages - 1
                              ? l10n.startListening
                              : l10n.continueLabel,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller, {
    required String hint,
    required int maxLength,
    FocusNode? focusNode,
    bool isNumber = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      focusNode: focusNode,
      // Otherwise a remote control would select "Skip" first.
      autofocus: isTv && !isNumber,
      maxLength: maxLength,
      keyboardType: isNumber ? TextInputType.number : TextInputType.name,
      inputFormatters: [if (isNumber) FilteringTextInputFormatter.digitsOnly],
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) {
        if (_canContinue) _next();
      },
      style: TextStyle(
        color: colors.onSurface,
        fontSize: 30,
        fontWeight: FontWeight.w700,
      ),
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        border: UnderlineInputBorder(
          borderSide: BorderSide(color: colors.outline, width: 2),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: colors.outline, width: 2),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: colors.primary, width: 3),
        ),
      ),
    );
  }

  Widget _buildQuestion({
    required String title,
    required String note,
    required Widget child,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: appSkin.value.heading(34, colors.onSurface)),
            const SizedBox(height: 28),
            child,
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  FluentIcons.lock_closed_16_regular,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    note,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GenderCard extends StatelessWidget {
  const _GenderCard({
    required this.label,
    required this.skin,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final AppSkin skin;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: RemoteTap(
        onTap: onTap,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutBack,
          scale: isSelected ? 1 : 0.94,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                height: 210,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    width: 3,
                    color: isSelected ? colors.primary : colors.outlineVariant,
                  ),
                ),
                child: SkinPreview(skin: skin, palette: paletteOfSkin(skin)),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? colors.primary : colors.onSurface,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
