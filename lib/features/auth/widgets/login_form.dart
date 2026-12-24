import 'package:flutter/material.dart';
import '../../../core/utils/validators.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/l10n/app_localizations.dart';
import 'password_reset_dialog.dart';

class LoginForm extends StatefulWidget {
  final bool isRegisterMode;
  final void Function(String email, String password) onSubmit;
  final bool isLoading;

  const LoginForm({
    super.key,
    required this.isRegisterMode,
    required this.onSubmit,
    this.isLoading = false,
  });

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      widget.onSubmit(_emailController.text.trim(), _passwordController.text);
    }
  }

  Future<void> _forgotPassword() async {
    final sentTo = await showDialog<String>(
      context: context,
      builder: (_) => PasswordResetDialog(email: _emailController.text.trim()),
    );
    // The player comes back to sign in: their address is already filled in.
    if (sentTo != null && mounted) _emailController.text = sentTo;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            style: AppTextStyles.bodyMedium,
            decoration: InputDecoration(
              labelText: l10n.authEmail,
              prefixIcon: const Icon(Icons.email_outlined, color: AppColors.textMuted),
            ),
            validator: (v) => Validators.validateEmail(v, l10n: l10n),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            style: AppTextStyles.bodyMedium,
            decoration: InputDecoration(
              labelText: l10n.authPassword,
              prefixIcon: const Icon(Icons.lock_outlined, color: AppColors.textMuted),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: AppColors.textMuted,
                ),
                onPressed: () {
                  setState(() => _obscurePassword = !_obscurePassword);
                },
              ),
            ),
            validator: (v) => Validators.validatePassword(v, l10n: l10n),
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: widget.isLoading ? null : _submit,
            child: widget.isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    widget.isRegisterMode ? l10n.authRegister : l10n.authSignIn,
                    style: AppTextStyles.labelLarge.copyWith(color: AppColors.inkBrown),
                  ),
          ),
          if (!widget.isRegisterMode) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: widget.isLoading ? null : _forgotPassword,
                child: Text(
                  l10n.authForgotPassword,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.goldAccent,
                    decoration: TextDecoration.underline,
                    decorationColor: AppColors.goldAccent,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
