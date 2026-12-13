import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../controllers/auth_controller.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/otp_flow_diagnostics.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'dart:async';

class OtpVerificationScreen extends ConsumerStatefulWidget {
  final String verificationId;
  final String phoneNumber;
  final String verificationType; // 'login' or 'phone_link' or 'register'
  final String? correlationId;
  final Map<String, dynamic>? registrationData;

  const OtpVerificationScreen({
    super.key,
    required this.verificationId,
    required this.phoneNumber,
    this.verificationType = 'login',
    this.correlationId,
    this.registrationData,
  });

  @override
  ConsumerState<OtpVerificationScreen> createState() =>
      _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends ConsumerState<OtpVerificationScreen> {
  final List<TextEditingController> _controllers = List.generate(
    6,
    (index) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(6, (index) => FocusNode());
  Timer? _timer;
  int _start = 60;
  bool _isResendEnabled = false;
  late String _activeVerificationId;
  int? _resendToken;
  bool _emailOtpVerified = false;
  bool _phoneAutoVerifyStarted = false;

  @override
  void initState() {
    super.initState();
    _activeVerificationId = widget.verificationId;
    startTimer();
  }

  void startTimer() {
    const oneSec = Duration(seconds: 1);
    _timer = Timer.periodic(oneSec, (Timer timer) {
      if (_start == 0) {
        setState(() {
          timer.cancel();
          _isResendEnabled = true;
        });
      } else {
        setState(() {
          _start--;
        });
      }
    });
  }

  @override
  void dispose() {
    debugPrint('[OTP_TRACE] OtpVerificationScreen dispose() called');
    _timer?.cancel();
    for (var controller in _controllers) {
      controller.dispose();
    }
    for (var node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  bool _isProcessing = false;

  void _verifyOtp() {
    debugPrint('[OTP_TRACE] _verifyOtp called. type=${widget.verificationType}, isProcessing=$_isProcessing');
    if (_isProcessing) return;
    String otp = _controllers.map((e) => e.text).join();
    if (otp.length == 6) {
      setState(() {
        _isProcessing = true;
      });
      debugPrint('[OTP_TRACE] 6-digit OTP entered. Dispatching verification...');
      if (widget.verificationType == 'email_register') {
        final regData = widget.registrationData!;
        final email = regData['email'] as String;
        final Future<bool> emailCheckFuture = _emailOtpVerified
            ? Future.value(true)
            : ref
                .read(authControllerProvider.notifier)
                .verifyEmailOtp(context, email, otp);
        emailCheckFuture.then((verified) {
          if (!mounted) return;
          if (verified) {
            _emailOtpVerified = true;
            final phoneNumber = regData['phoneNumber'] as String?;
            if (phoneNumber != null && phoneNumber.trim().isNotEmpty) {
              setState(() {
                _isProcessing = false;
                _phoneAutoVerifyStarted = false;
              });
              final formattedPhone = phoneNumber.startsWith('+')
                  ? phoneNumber
                  : '+91$phoneNumber';
              final regCorrId = OtpFlowDiagnostics.generateCorrelationId(
                OtpFlowDiagnostics.flowAccountCreation,
              );
              OtpFlowDiagnostics.log(
                flowId: OtpFlowDiagnostics.flowAccountCreation,
                correlationId: regCorrId,
                stage: OtpFlowDiagnostics.stagePhoneSubmitStarted,
                status: OtpFlowDiagnostics.statusStarted,
                details:
                    'Account creation phone OTP initiated: ${OtpFlowDiagnostics.maskPhone(formattedPhone)}',
              );
              ref.read(authControllerProvider.notifier).sendOtp(
                context: context,
                phoneNumber: formattedPhone,
                correlationId: regCorrId,
                flowId: OtpFlowDiagnostics.flowAccountCreation,
                onCodeSentWithToken: (vId, resendToken) {
                  if (mounted) {
                    _resendToken = resendToken;
                    OtpFlowDiagnostics.log(
                      flowId: OtpFlowDiagnostics.flowAccountCreation,
                      correlationId: regCorrId,
                      stage: OtpFlowDiagnostics.stageOtpScreenNavigationStarted,
                      status: OtpFlowDiagnostics.statusStarted,
                      details:
                          'Navigating to phone OTP stage with vId=${OtpFlowDiagnostics.maskVerificationId(vId)}',
                    );
                    context.pushReplacement(
                      '/otp-verification',
                      extra: {
                        'verificationId': vId,
                        'phoneNumber': formattedPhone,
                        'verificationType': 'register',
                        'correlationId': regCorrId,
                        'registrationData': regData,
                      },
                    );
                  }
                },
                onVerificationFailed: (error, friendlyMessage) {
                  if (mounted) {
                    setState(() => _isProcessing = false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(friendlyMessage),
                        backgroundColor: Colors.red[700],
                      ),
                    );
                  }
                },
                verificationCompleted: (credential) {
                  if (!mounted || _phoneAutoVerifyStarted) return;
                  setState(() {
                    _phoneAutoVerifyStarted = true;
                    _isProcessing = true;
                  });
                  ref.read(authControllerProvider.notifier).completeRegistration(
                    context,
                    email: regData['email'],
                    password: regData['password'],
                    firstName: regData['firstName'],
                    lastName: regData['lastName'],
                    phoneNumber: formattedPhone,
                    credential: credential,
                    correlationId: regCorrId,
                  ).whenComplete(() {
                    if (mounted) setState(() => _isProcessing = false);
                  });
                },
              );
            } else {
              ref.read(authControllerProvider.notifier).signUpWithEmail(
                context,
                email: regData['email'],
                password: regData['password'],
                firstName: regData['firstName'],
                lastName: regData['lastName'],
                phoneNumber: null,
                shouldNavigate: true,
              ).whenComplete(() {
                if (mounted) setState(() => _isProcessing = false);
              });
            }
          } else {
            setState(() => _isProcessing = false);
          }
        }).catchError((_) {
          if (mounted) setState(() => _isProcessing = false);
        });
      } else if (widget.verificationType == 'phone_link') {
        final correlationId = widget.correlationId ??
            OtpFlowDiagnostics.generateCorrelationId(
                OtpFlowDiagnostics.flowProfilePhoneUpdate);
        OtpFlowDiagnostics.log(
          flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
          correlationId: correlationId,
          stage: OtpFlowDiagnostics.stageOtpSubmitStarted,
          status: OtpFlowDiagnostics.statusStarted,
          details: 'Phone: ${OtpFlowDiagnostics.maskPhone(widget.phoneNumber)}',
        );

        final trimmedVId = _activeVerificationId.trim();
        final trimmedCode = otp.trim();

        if (trimmedVId.isEmpty || trimmedCode.length != 6) {
          OtpFlowDiagnostics.log(
            flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
            correlationId: correlationId,
            stage: OtpFlowDiagnostics.stageFlowFailed,
            status: OtpFlowDiagnostics.statusFailure,
            details:
                'Validation failed: vIdLength=${trimmedVId.length}, codeLength=${trimmedCode.length}',
          );
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text(
                    'This verification code has expired. Please request a new one.')),
          );
          setState(() => _isProcessing = false);
          return;
        }

        OtpFlowDiagnostics.log(
          flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
          correlationId: correlationId,
          stage: OtpFlowDiagnostics.stageOtpValidationCompleted,
          status: OtpFlowDiagnostics.statusSuccess,
        );

        ref
            .read(authControllerProvider.notifier)
            .verifyUpdatePhoneOtp(context, trimmedVId, trimmedCode,
                correlationId: correlationId)
            .then((saved) {
          if (!mounted || !saved) return;
          context.go('/home');
        }).whenComplete(() {
          if (mounted) setState(() => _isProcessing = false);
        });
      } else if (widget.verificationType == 'register') {
        final correlationId = widget.correlationId ??
            OtpFlowDiagnostics.generateCorrelationId(
                OtpFlowDiagnostics.flowAccountCreation);
        OtpFlowDiagnostics.log(
          flowId: OtpFlowDiagnostics.flowAccountCreation,
          correlationId: correlationId,
          stage: OtpFlowDiagnostics.stageOtpSubmitStarted,
          status: OtpFlowDiagnostics.statusStarted,
          details: 'Phone: ${OtpFlowDiagnostics.maskPhone(widget.phoneNumber)}',
        );

        final trimmedVId = _activeVerificationId.trim();
        final trimmedCode = otp.trim();

        if (trimmedVId.isEmpty || trimmedCode.length != 6) {
          OtpFlowDiagnostics.log(
            flowId: OtpFlowDiagnostics.flowAccountCreation,
            correlationId: correlationId,
            stage: OtpFlowDiagnostics.stageFlowFailed,
            status: OtpFlowDiagnostics.statusFailure,
            details:
                'Validation failed: vIdLength=${trimmedVId.length}, codeLength=${trimmedCode.length}',
          );
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text(
                    'This verification code has expired. Please request a new one.')),
          );
          setState(() => _isProcessing = false);
          return;
        }

        OtpFlowDiagnostics.log(
          flowId: OtpFlowDiagnostics.flowAccountCreation,
          correlationId: correlationId,
          stage: OtpFlowDiagnostics.stageOtpValidationCompleted,
          status: OtpFlowDiagnostics.statusSuccess,
        );

        final regData = widget.registrationData!;
        final credential = PhoneAuthProvider.credential(
          verificationId: trimmedVId,
          smsCode: trimmedCode,
        );
        OtpFlowDiagnostics.log(
          flowId: OtpFlowDiagnostics.flowAccountCreation,
          correlationId: correlationId,
          stage: OtpFlowDiagnostics.stageFirebaseCredentialCreated,
          status: OtpFlowDiagnostics.statusSuccess,
        );

        ref
            .read(authControllerProvider.notifier)
            .completeRegistration(
              context,
              email: regData['email'],
              password: regData['password'],
              firstName: regData['firstName'],
              lastName: regData['lastName'],
              phoneNumber: regData['phoneNumber'],
              credential: credential,
              correlationId: correlationId,
            )
            .whenComplete(() {
          if (mounted) setState(() => _isProcessing = false);
        });
      } else {
        final correlationId = widget.correlationId ??
            OtpFlowDiagnostics.generateCorrelationId(
                OtpFlowDiagnostics.flowPhoneSignIn);
        OtpFlowDiagnostics.log(
          flowId: OtpFlowDiagnostics.flowPhoneSignIn,
          correlationId: correlationId,
          stage: OtpFlowDiagnostics.stageOtpSubmitStarted,
          status: OtpFlowDiagnostics.statusStarted,
          details: 'Phone: ${OtpFlowDiagnostics.maskPhone(widget.phoneNumber)}',
        );

        final trimmedVId = _activeVerificationId.trim();
        final trimmedCode = otp.trim();

        if (trimmedVId.isEmpty || trimmedCode.length != 6) {
          OtpFlowDiagnostics.log(
            flowId: OtpFlowDiagnostics.flowPhoneSignIn,
            correlationId: correlationId,
            stage: OtpFlowDiagnostics.stageFlowFailed,
            status: OtpFlowDiagnostics.statusFailure,
            details:
                'Validation failed: vIdLength=${trimmedVId.length}, codeLength=${trimmedCode.length}',
          );
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text(
                    'This verification code has expired. Please request a new one.')),
          );
          setState(() => _isProcessing = false);
          return;
        }

        OtpFlowDiagnostics.log(
          flowId: OtpFlowDiagnostics.flowPhoneSignIn,
          correlationId: correlationId,
          stage: OtpFlowDiagnostics.stageOtpValidationCompleted,
          status: OtpFlowDiagnostics.statusSuccess,
        );

        debugPrint('[OTP_TRACE] Dispatching verifyOtp for phone login...');
        ref
            .read(authControllerProvider.notifier)
            .verifyOtp(context, trimmedVId, trimmedCode,
                correlationId: correlationId)
            .whenComplete(() {
          debugPrint(
              '[OTP_TRACE] verifyOtp future finished. mounted=$mounted');
          if (mounted) setState(() => _isProcessing = false);
        });
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid 6-digit OTP')),
      );
    }
  }

  void _resendOtp() {
    if (widget.verificationType == 'email_register') {
      final regData = widget.registrationData;
      final email = regData?['email'] ?? widget.phoneNumber;
      setState(() => _emailOtpVerified = false);
      ref.read(authControllerProvider.notifier).sendEmailOtp(context, email);
    } else if (widget.verificationType == 'phone_link') {
      ref
          .read(authControllerProvider.notifier)
          .sendUpdatePhoneOtpWithCallback(
            context: context,
            phoneNumber: widget.phoneNumber,
            forceResendingToken: _resendToken,
            correlationId: widget.correlationId,
            onCodeSent: (newVId) {
              if (mounted) {
                setState(() => _activeVerificationId = newVId);
              }
            },
            onCodeSentWithToken: (newVId, newToken) {
              if (mounted) {
                setState(() {
                  _activeVerificationId = newVId;
                  _resendToken = newToken;
                });
              }
            },
            onVerificationFailed: (error, friendlyMessage) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(friendlyMessage),
                    backgroundColor: Colors.red[700],
                  ),
                );
              }
            },
            onAutoVerified: (credential) {
              ref
                  .read(authControllerProvider.notifier)
                  .verifyUpdatePhoneCredential(
                    context,
                    credential,
                    correlationId: widget.correlationId,
                  )
                  .then((saved) {
                if (saved && mounted) {
                  context.go('/home');
                }
              });
            },
          );
    } else {
      final flowId = widget.verificationType == 'register'
          ? OtpFlowDiagnostics.flowAccountCreation
          : OtpFlowDiagnostics.flowPhoneSignIn;
      ref.read(authControllerProvider.notifier).sendOtp(
            context: context,
            phoneNumber: widget.phoneNumber,
            forceResendingToken: _resendToken,
            correlationId: widget.correlationId,
            flowId: flowId,
            onCodeSentWithToken: (newVId, newToken) {
              if (mounted) {
                setState(() {
                  _activeVerificationId = newVId;
                  _resendToken = newToken;
                });
              }
            },
            onVerificationFailed: (error, friendlyMessage) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(friendlyMessage),
                    backgroundColor: Colors.red[700],
                  ),
                );
              }
            },
            verificationCompleted: (credential) {
              if (!mounted) return;
              if (widget.verificationType == 'register' &&
                  widget.registrationData != null) {
                final regData = widget.registrationData!;
                ref.read(authControllerProvider.notifier).completeRegistration(
                      context,
                      email: regData['email'],
                      password: regData['password'],
                      firstName: regData['firstName'],
                      lastName: regData['lastName'],
                      phoneNumber:
                          (regData['phoneNumber'] as String?) ??
                          widget.phoneNumber,
                      credential: credential,
                      correlationId: widget.correlationId,
                    );
              } else if (widget.verificationType == 'login') {
                ref
                    .read(authControllerProvider.notifier)
                    .completePhoneLogin(
                      context,
                      credential,
                      correlationId: widget.correlationId,
                    );
              }
            },
          );
    }
    setState(() {
      _start = 60;
      _isResendEnabled = false;
    });
    startTimer();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;
    final borderColor = isDark ? Colors.grey[800]! : Colors.grey[300]!;

    final isEmail = widget.verificationType == 'email_register';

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
            // Splash Image Header with Back Button
            Stack(
              children: [
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.35,
                  width: double.infinity,
                  child: Image.asset(
                    'assets/images/splash.png',
                    fit: BoxFit.cover,
                    color: textColor,
                  ),
                ),
                Positioned(
                  top: MediaQuery.of(context).padding.top + 10,
                  left: 16,
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white10 : Colors.black12,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.arrow_back,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ],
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
                    isEmail ? 'VERIFY EMAIL' : 'VERIFY PHONE',
                    style: GoogleFonts.jost(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enter the code sent to ${widget.phoneNumber}',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 48),

                  // OTP Fields
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(6, (index) {
                      return SizedBox(
                        width: 45,
                        height: 60,
                        child: TextField(
                          controller: _controllers[index],
                          focusNode: _focusNodes[index],
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          maxLength: 1,
                          cursorColor: AppColors.primaryBrand,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            enabledBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: borderColor),
                            ),
                            focusedBorder: UnderlineInputBorder(
                              borderSide: BorderSide(
                                color: AppColors.primaryBrand,
                                width: 1.5,
                              ),
                            ),
                            contentPadding: const EdgeInsets.only(bottom: 8),
                          ),
                          onChanged: (value) {
                            if (value.isNotEmpty && index < 5) {
                              _focusNodes[index + 1].requestFocus();
                            } else if (value.isEmpty && index > 0) {
                              _focusNodes[index - 1].requestFocus();
                            }
                            if (value.isNotEmpty && index == 5) {
                              // Optional: auto-submit when filled
                              _verifyOtp();
                            }
                          },
                        ),
                      );
                    }),
                  ),

                  const SizedBox(height: 48),

                  // Verify Button (Sharp rectangular, black)
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: authState.isLoading ? null : _verifyOtp,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryBrand, // Pantone 320C
                        foregroundColor: backgroundColor, // White text
                        elevation: 0,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ), // Sharp edges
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
                              'VERIFY',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  Center(
                    child: GestureDetector(
                      onTap: _isResendEnabled ? _resendOtp : null,
                      child: Text(
                        _isResendEnabled
                            ? 'Resend Code'
                            : 'Resend Code in $_start s',
                        style: TextStyle(
                          color: _isResendEnabled
                              ? AppColors.primaryBrand
                              : Colors.grey,
                          fontSize: 14,
                          decoration: _isResendEnabled
                              ? TextDecoration.underline
                              : TextDecoration.none,
                          fontWeight: FontWeight.w500,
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
      ),
      ),
      ),
    );
  }
}
