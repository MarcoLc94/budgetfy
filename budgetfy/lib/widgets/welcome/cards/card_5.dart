import 'package:flutter/material.dart';
import '../../../core/app_theme.dart';
import 'package:provider/provider.dart';

import '../../../avatar/avatar_gender.dart';
import '../../../core/avatar_strings.dart';
import '../../../providers/settings_provider.dart';
import '../../../screens/avatar_edit_screen.dart' show GenderPicker;
import '../../avatar/avatar_bust.dart';

/// Último paso de la introducción: tu nombre y tu personaje.
class Card5 extends StatefulWidget {
  final VoidCallback onDone;
  const Card5({super.key, required this.onDone});

  @override
  State<Card5> createState() => _Card5State();
}

class _Card5State extends State<Card5> {
  late final TextEditingController _name = TextEditingController(
    text: context.read<SettingsProvider>().alias,
  );
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_name.text.trim().isEmpty || _saving) return;
    setState(() => _saving = true);
    await context.read<SettingsProvider>().setAlias(_name.text);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final s = settings.strings;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 24),
      child: Column(
        children: [
          // Vista previa del personaje elegido (se carga al cambiar).
          const AvatarBust(size: 150),
          const SizedBox(height: 24),
          Text(
            s.onboardingMeetTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            s.onboardingMeetBody,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 15,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            style: const TextStyle(color: Colors.white, fontSize: 18),
            cursorColor: Colors.white,
            decoration: InputDecoration(
              hintText: s.onboardingNameHint,
              hintStyle: const TextStyle(color: Colors.white38),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.1),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _start(),
          ),
          const SizedBox(height: 14),
          GenderPicker(
            value: settings.avatarGender,
            light: true,
            onChanged:
                (AvatarGender g) =>
                    context.read<SettingsProvider>().setAvatarGender(g),
          ),
          const SizedBox(height: 28),
          ElevatedButton(
            onPressed: _name.text.trim().isEmpty || _saving ? null : _start,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brandLime,
              foregroundColor: AppColors.brandNavy,
              disabledBackgroundColor: Colors.white24,
              padding: const EdgeInsets.symmetric(horizontal: 50, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              s.onboardingStart,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
