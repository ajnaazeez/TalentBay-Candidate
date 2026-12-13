import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl_phone_field/intl_phone_field.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/gestures.dart';

import '../controllers/auth_controller.dart';
import '../../../../core/utils/firebase_error_handler.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/theme/app_colors.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _phoneController = TextEditingController();
  bool _isPasswordVisible = false;
  bool _agreedToTerms = false;
  String _fullPhoneNumber = '';
  String? _emailError;
  String? _phoneError;

  @override
  void initState() {
    super.initState();
    _emailController.addListener(_onEmailChanged);
    _phoneController.addListener(_onPhoneChanged);
  }

  void _onEmailChanged() {
    if (_emailError != null) {
      setState(() => _emailError = null);
    }
  }

  void _onPhoneChanged() {
    if (_phoneError != null) {
      setState(() => _phoneError = null);
    }
  }

  @override
  void dispose() {
    _emailController.removeListener(_onEmailChanged);
    _phoneController.removeListener(_onPhoneChanged);
    _emailController.dispose();
    _passwordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _showRecruiterDuplicateDialog(String message) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Row(
          children: [
            Icon(Icons.error_outline, color: Colors.redAccent, size: 24),
            SizedBox(width: 8),
            Text('Account Notice',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _signUp() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();

    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid email address.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    if (password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 6 characters long.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    if (!_agreedToTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please agree to the Terms and Conditions to continue.',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final rawPhone = _phoneController.text.trim();
    final candidatePhone = _fullPhoneNumber.isNotEmpty ? _fullPhoneNumber : rawPhone;
    String? normalizedPhone;
    if (candidatePhone.isNotEmpty) {
      normalizedPhone = PhoneUtils.normalizeE164(candidatePhone);
      if (!PhoneUtils.isValidE164(normalizedPhone)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Mobile number looks incomplete. Enter a valid number, or leave it empty and add it later from your profile.',
            ),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }
    }

    setState(() {
      _emailError = null;
      _phoneError = null;
    });

    // Send Email OTP first for email verification
    final sent = await ref
        .read(authControllerProvider.notifier)
        .sendEmailOtp(
          context,
          email,
          phoneNumber: normalizedPhone,
          showErrorSnackBar: false,
        );

    if (sent && mounted) {
      context.push(
        '/otp-verification',
        extra: {
          'verificationId': 'email_otp_$email',
          'phoneNumber': email,
          'verificationType': 'email_register',
          'registrationData': {
            'email': email,
            'password': password,
            'firstName': firstName,
            'lastName': lastName,
            'phoneNumber': normalizedPhone,
          },
        },
      );
    } else if (mounted) {
      final error = ref.read(authControllerProvider).error;
      if (error != null) {
        final errorMsg = FirebaseErrorHandler.getMessage(error);
        final lower = errorMsg.toLowerCase();
        if (lower.contains('recruiter') && (lower.contains('email') || lower.contains('mail'))) {
          const msg = FirebaseErrorHandler.recruiterEmailErrorMessage;
          setState(() {
            _emailError = msg;
          });
          _showRecruiterDuplicateDialog(msg);
        } else if (lower.contains('recruiter') &&
            (lower.contains('phone') || lower.contains('mobile') || lower.contains('number'))) {
          const msg = FirebaseErrorHandler.recruiterPhoneErrorMessage;
          setState(() {
            _phoneError = msg;
          });
          _showRecruiterDuplicateDialog(msg);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(errorMsg),
              backgroundColor: Colors.red[700],
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    // H&M Aesthetic
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;
    final subTextColor = isDark ? Colors.grey[400] : Colors.grey[600];
    final borderColor = isDark ? Colors.grey[800]! : Colors.grey[300]!;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 500),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              // Splash Header
              SizedBox(
                height: MediaQuery.of(context).size.height * 0.30,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      'assets/images/splash.png',
                      fit: BoxFit.cover,
                      color: textColor,
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24.0,
                  vertical: 32.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'REGISTER',
                      style: TextStyle(
                        fontFamily: 'Futura',
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Create your new account',
                      style: TextStyle(
                        fontSize: 14,
                        color: subTextColor,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Fields
                    Row(
                      children: [
                        Expanded(
                          child: _buildTextField(
                            controller: _firstNameController,
                            label: 'First Name',
                            textColor: textColor,
                            subTextColor: subTextColor,
                            borderColor: borderColor,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildTextField(
                            controller: _lastNameController,
                            label: 'Last Name',
                            textColor: textColor,
                            subTextColor: subTextColor,
                            borderColor: borderColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    _buildTextField(
                      controller: _emailController,
                      label: 'Email',
                      textColor: textColor,
                      subTextColor: subTextColor,
                      borderColor: _emailError != null ? Colors.redAccent : borderColor,
                      keyboardType: TextInputType.emailAddress,
                    ),
                    if (_emailError != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.error_outline,
                              size: 16, color: Colors.redAccent),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _emailError!,
                              key: const Key('recruiter_email_error_text'),
                              style: const TextStyle(
                                color: Colors.redAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 24),

                    _buildTextField(
                      controller: _passwordController,
                      label: 'Password',
                      textColor: textColor,
                      subTextColor: subTextColor,
                      borderColor: borderColor,
                      obscureText: !_isPasswordVisible,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _isPasswordVisible
                              ? Icons.visibility
                              : Icons.visibility_off,
                          color: subTextColor,
                          size: 20,
                        ),
                        onPressed: () {
                          setState(() {
                            _isPasswordVisible = !_isPasswordVisible;
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 24),

                    IntlPhoneField(
                      controller: _phoneController,
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.w500,
                      ),
                      cursorColor: textColor,
                      initialCountryCode: 'IN',
                      dropdownTextStyle: TextStyle(color: textColor),
                      dropdownIcon: Icon(
                        Icons.arrow_drop_down,
                        color: subTextColor,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Mobile Number (Optional)',
                        labelStyle: TextStyle(
                            color: _phoneError != null
                                ? Colors.redAccent
                                : subTextColor),
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(
                              color: _phoneError != null
                                  ? Colors.redAccent
                                  : borderColor),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(
                            color: _phoneError != null
                                ? Colors.redAccent
                                : AppColors.primaryBrand,
                            width: 1.5,
                          ),
                        ),
                        contentPadding: const EdgeInsets.only(bottom: 8),
                        counterText: '',
                      ),
                      languageCode: "en",
                      onChanged: (phone) {
                        _fullPhoneNumber = phone.completeNumber;
                        if (_phoneError != null) {
                          setState(() {
                            _phoneError = null;
                          });
                        }
                      },
                      onCountryChanged: (country) {
                        final digits =
                            _phoneController.text.replaceAll(RegExp(r'\D'), '');
                        _fullPhoneNumber = digits.isNotEmpty
                            ? '+${country.dialCode}$digits'
                            : '';
                      },
                    ),
                    if (_phoneError != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.error_outline,
                              size: 16, color: Colors.redAccent),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _phoneError!,
                              key: const Key('recruiter_phone_error_text'),
                              style: const TextStyle(
                                color: Colors.redAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 32),

                    // T&C Checkbox
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 24,
                          width: 24,
                          child: Checkbox(
                            value: _agreedToTerms,
                            activeColor: textColor,
                            checkColor: backgroundColor,
                            side: BorderSide(
                              color: subTextColor ?? Colors.grey,
                              width: 1.5,
                            ),
                            onChanged: (value) {
                              setState(() {
                                _agreedToTerms = value ?? false;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                _agreedToTerms = !_agreedToTerms;
                              });
                            },
                            child: RichText(
                              text: TextSpan(
                                text: 'I agree to the ',
                                style: TextStyle(
                                  color: subTextColor,
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                                children: [
                                  TextSpan(
                                    text: 'Terms & Conditions',
                                    style: TextStyle(
                                      color: AppColors.primaryBrand,
                                      fontWeight: FontWeight.w700,
                                      decoration: TextDecoration.underline,
                                    ),
                                    recognizer: TapGestureRecognizer()
                                      ..onTap = () {
                                        context.push('/terms-and-conditions');
                                      },
                                  ),
                                  TextSpan(text: ' and '),
                                  TextSpan(
                                    text: 'Privacy Policy',
                                    style: TextStyle(
                                      color: AppColors.primaryBrand,
                                      fontWeight: FontWeight.w700,
                                      decoration: TextDecoration.underline,
                                    ),
                                    recognizer: TapGestureRecognizer()
                                      ..onTap = () async {
                                        final url = Uri.parse(
                                          'https://www.waqtixllp.com/privacy-and-policy',
                                        );
                                        if (await canLaunchUrl(url)) {
                                          await launchUrl(
                                            url,
                                            mode:
                                                LaunchMode.externalApplication,
                                          );
                                        }
                                      },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 32),

                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: authState.isLoading ? null : _signUp,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryBrand,
                          foregroundColor: backgroundColor,
                          elevation: 0,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.zero,
                          ),
                        ),
                        child: authState.isLoading
                            ? SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: backgroundColor,
                                ),
                              )
                            : const Text(
                                'BECOME A MEMBER',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.0,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (authState.hasError &&
                        !authState.isLoading &&
                        _emailError == null &&
                        _phoneError == null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16.0),
                        child: Text(
                          FirebaseErrorHandler.getMessage(authState.error!),
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                          ),
                        ),
                      ),

                    Center(
                      child: GestureDetector(
                        onTap: () {
                          context.go('/login');
                        },
                        child: RichText(
                          text: TextSpan(
                            text: 'Already a member? ',
                            style: TextStyle(color: subTextColor, fontSize: 13),
                            children: [
                              TextSpan(
                                text: 'Sign in',
                                style: TextStyle(
                                  color: AppColors.primaryBrand,
                                  fontWeight: FontWeight.w700,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required Color textColor,
    required Color? subTextColor,
    required Color borderColor,
    bool obscureText = false,
    TextInputType? keyboardType,
    String? prefixText,
    Widget? suffixIcon,
  }) {
    return TextField(
      controller: controller,
      style: TextStyle(color: textColor, fontWeight: FontWeight.w500),
      cursorColor: textColor,
      obscureText: obscureText,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: subTextColor),
        prefixText: prefixText,
        prefixStyle: TextStyle(color: textColor, fontWeight: FontWeight.w500),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: AppColors.primaryBrand, width: 1.5),
        ),
        contentPadding: const EdgeInsets.only(bottom: 8),
        suffixIcon: suffixIcon,
        isDense: true,
      ),
    );
  }
}
