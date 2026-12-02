import 'package:flutter/material.dart';
import '../../../core/app_theme.dart';

class Card4 extends StatelessWidget {
  final VoidCallback? onFinish;
  const Card4({super.key, this.onFinish});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Se encoge en pantallas bajas para que el texto y el botón quepan.
          Flexible(
            child: Image.asset(
              'assets/images/App-monetization.gif',
              height: 320,
            ),
          ),
          const SizedBox(height: 32),
          const Text(
            'Mi presupuesto nace para ayudarte, Controla tus gastos, entiende tus ingresos y toma mejores decisiones.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: Colors.white70, height: 1.5),
          ),
          const SizedBox(height: 50),
          ElevatedButton(
            onPressed: onFinish,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brandLime,
              foregroundColor: AppColors.brandNavy,
              padding: const EdgeInsets.symmetric(horizontal: 50, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 4,
            ),
            child: const Text(
              'Continuar',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
