import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../candidate/models/profile_sections.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../auth/repositories/auth_repository.dart';
import '../controllers/candidate_controller.dart';
import 'package:intl_phone_field/intl_phone_field.dart';
import 'package:csc_picker_plus/csc_picker_plus.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart'; // Added for date masking
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/utils/firebase_error_handler.dart';
import '../../../../core/utils/otp_flow_diagnostics.dart';

class EditProfileBasicScreen extends ConsumerStatefulWidget {
  const EditProfileBasicScreen({super.key});

  @override
  ConsumerState<EditProfileBasicScreen> createState() =>
      _EditProfileBasicScreenState();
}

class _EditProfileBasicScreenState
    extends ConsumerState<EditProfileBasicScreen> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _firstNameController;
  late TextEditingController _lastNameController;
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  late TextEditingController _cityController;
  late TextEditingController _stateController;
  late TextEditingController _countryController;
  late TextEditingController _nationalityController;
  late TextEditingController _designationController;
  late TextEditingController _linkedinController;

  // New fields
  late TextEditingController _dobController; // Controller for Date of Birth
  final _dobFormatter = MaskTextInputFormatter(
    mask: '##-##-####',
    filter: {"#": RegExp(r'[0-9]')},
    type: MaskAutoCompletionType.lazy,
  );

  String _completePhoneNumber = '';
  DateTime? _selectedDob;
  String? _selectedGender;
  Map<String, String> _languages = {}; // Language: Proficiency

  final List<String> _genderOptions = [
    'Male',
    'Female',
    'Other',
    'Prefer not to say',
  ];

  final List<String> _commonLanguages = [
    'English',
    'Hindi',
    'Spanish',
    'French',
    'German',
    'Chinese',
    'Japanese',
    'Arabic',
    'Portuguese',
    'Russian',
    'Italian',
    'Korean',
    'Tamil',
    'Telugu',
    'Bengali',
    'Marathi',
    'Gujarati',
    'Kannada',
    'Malayalam',
    'Punjabi',
  ];

  final List<String> _proficiencyLevels = [
    'Beginner',
    'Intermediate',
    'Advanced',
    'Native',
  ];

  @override
  void initState() {
    super.initState();
    final candidate = ref.read(candidateControllerProvider).value;
    _firstNameController = TextEditingController(
      text: candidate?.firstName ?? '',
    );
    _lastNameController = TextEditingController(
      text: candidate?.lastName ?? '',
    );
    _emailController = TextEditingController(text: candidate?.email ?? '');

    // Initialize Phone
    String initialPhone = candidate?.phoneNumber ?? '';
    // Basic Handling for +91 - Ideally use phone parsing logic
    if (initialPhone.startsWith('+91')) {
      _phoneController = TextEditingController(
        text: initialPhone.substring(3).trim(),
      );
    } else if (initialPhone.startsWith('91') && initialPhone.length > 10) {
      _phoneController = TextEditingController(
        text: initialPhone.substring(2).trim(),
      );
    } else if (initialPhone.startsWith('+')) {
      _phoneController = TextEditingController(text: initialPhone);
    } else {
      _phoneController = TextEditingController(text: initialPhone);
    }

    _cityController = TextEditingController(
      text: candidate?.currentLocation?.city ?? '',
    );
    _stateController = TextEditingController(
      text: candidate?.currentLocation?.state ?? '',
    );
    _countryController = TextEditingController(
      text: candidate?.currentLocation?.country ?? '',
    );
    _nationalityController = TextEditingController(
      text: candidate?.nationality ?? '',
    );
    _designationController = TextEditingController(
      text: candidate?.designation ?? '',
    );
    _linkedinController = TextEditingController(
      text: candidate?.linkedinProfile ?? '',
    );

    // Initialize new fields
    _selectedDob = candidate?.dob;
    _dobController = TextEditingController(
      text: _selectedDob != null
          ? DateFormat('dd-MM-yyyy').format(_selectedDob!)
          : '',
    );

    _selectedGender = candidate?.gender;
    _languages = Map<String, String>.from(candidate?.languages ?? {});
    _completePhoneNumber = candidate?.phoneNumber ?? '';
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _countryController.dispose();
    _nationalityController.dispose();
    _designationController.dispose();
    _linkedinController.dispose();
    _dobController.dispose();
    super.dispose();
  }

  void _showAddLanguageDialog() {
    String? selectedLanguage;
    String selectedProficiency = 'Intermediate';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? AppColors.cardDark : AppColors.cardLight,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          title: Text(
            'Add Language',
            style: TextStyle(
              color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                dropdownColor: isDark
                    ? AppColors.cardDark
                    : AppColors.cardLight,
                style: TextStyle(
                  color: isDark
                      ? AppColors.textMainDark
                      : AppColors.textMainLight,
                ),
                decoration: InputDecoration(
                  labelText: 'Language',
                  labelStyle: TextStyle(
                    color: isDark
                        ? AppColors.textSubDark
                        : AppColors.textSubLight,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                    ),
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: AppColors.primaryBrand,
                      width: 1,
                    ),
                  ),
                ),
                initialValue: selectedLanguage,
                items: _commonLanguages
                    .where((lang) => !_languages.containsKey(lang))
                    .map(
                      (lang) =>
                          DropdownMenuItem(value: lang, child: Text(lang)),
                    )
                    .toList(),
                onChanged: (value) {
                  setDialogState(() {
                    selectedLanguage = value;
                  });
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                dropdownColor: isDark
                    ? AppColors.cardDark
                    : AppColors.cardLight,
                style: TextStyle(
                  color: isDark
                      ? AppColors.textMainDark
                      : AppColors.textMainLight,
                ),
                decoration: InputDecoration(
                  labelText: 'Proficiency',
                  labelStyle: TextStyle(
                    color: isDark
                        ? AppColors.textSubDark
                        : AppColors.textSubLight,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                    ),
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: AppColors.primaryBrand,
                      width: 1,
                    ),
                  ),
                ),
                initialValue: selectedProficiency,
                items: _proficiencyLevels
                    .map(
                      (level) =>
                          DropdownMenuItem(value: level, child: Text(level)),
                    )
                    .toList(),
                onChanged: (value) {
                  setDialogState(() {
                    selectedProficiency = value!;
                  });
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              style: TextButton.styleFrom(
                foregroundColor: isDark
                    ? AppColors.textSubDark
                    : AppColors.textSubLight,
              ),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (selectedLanguage != null) {
                  setState(() {
                    _languages[selectedLanguage!] = selectedProficiency;
                  });
                  Navigator.pop(context);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryBrand,
                foregroundColor: Colors.white,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.zero,
                ),
                elevation: 0,
              ),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }

  bool _isVerifyingOtp = false;
  bool _isSaving = false;
  int? _otpResendToken;

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red[700] : null,
      ),
    );
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (_formKey.currentState!.validate()) {
      final currentCandidate = ref.read(candidateControllerProvider).value;
      if (currentCandidate == null) {
        _showMessage(
          'Your profile is still loading. Please wait a moment and try again.',
          isError: true,
        );
        return;
      }

      final rawPhone = _phoneController.text.trim();
      if (rawPhone.isEmpty) {
        _showMessage(
          'Mobile number is mandatory. Add it so you can sign in with OTP.',
          isError: true,
        );
        return;
      }

      final normalizedInputPhone = PhoneUtils.normalizeE164(
        _completePhoneNumber.isNotEmpty ? _completePhoneNumber : rawPhone,
      );

      if (!PhoneUtils.isValidE164(normalizedInputPhone)) {
        _showMessage(
          'Please enter a valid mobile number. It is mandatory for your account.',
          isError: true,
        );
        return;
      }

      final existingCandidatePhone = PhoneUtils.normalizeE164(currentCandidate.phoneNumber ?? '');

      if (normalizedInputPhone != existingCandidatePhone) {
        // Phone number changed or newly added: verify via OTP first
        await _handlePhoneUpdate(normalizedInputPhone);
      } else {
        // No change in phone number, update profile
        setState(() => _isSaving = true);
        try {
          await _updateProfile(existingCandidatePhone);
        } finally {
          if (mounted) setState(() => _isSaving = false);
        }
      }
    } else {
      final rawPhone = _phoneController.text.trim();
      _showMessage(
        rawPhone.isEmpty
            ? 'Mobile number is mandatory. Add it so you can sign in with OTP.'
            : 'Please enter a valid mobile number. It is mandatory for your account.',
        isError: true,
      );
    }
  }

  Future<void> _handlePhoneUpdate(String formattedPhoneNumber) async {
    final rawPhone = _phoneController.text.trim();
    if (rawPhone.isEmpty) {
      _showMessage(
        'Mobile number is mandatory. Add it so you can sign in with OTP.',
        isError: true,
      );
      return;
    }

    final corrId = OtpFlowDiagnostics.generateCorrelationId(
      OtpFlowDiagnostics.flowProfilePhoneUpdate,
    );
    OtpFlowDiagnostics.log(
      flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
      correlationId: corrId,
      stage: OtpFlowDiagnostics.stagePhoneSubmitStarted,
      status: OtpFlowDiagnostics.statusStarted,
      details:
          'Profile phone update initiated: ${OtpFlowDiagnostics.maskPhone(formattedPhoneNumber)}',
    );

    if (!PhoneUtils.isValidE164(formattedPhoneNumber)) {
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: corrId,
        stage: OtpFlowDiagnostics.stagePhoneValidationCompleted,
        status: OtpFlowDiagnostics.statusFailure,
        details: 'Invalid E.164 phone format',
      );
      _showMessage(
        'Please enter a valid mobile number. It is mandatory for your account.',
        isError: true,
      );
      return;
    }

    OtpFlowDiagnostics.log(
      flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
      correlationId: corrId,
      stage: OtpFlowDiagnostics.stagePhoneValidationCompleted,
      status: OtpFlowDiagnostics.statusSuccess,
    );

    final authController = ref.read(authControllerProvider.notifier);
    if (mounted) {
      setState(() => _isSaving = true);
    }

    // Send OTP using callback
    await authController.sendUpdatePhoneOtpWithCallback(
      context: context,
      phoneNumber: formattedPhoneNumber,
      correlationId: corrId,
      forceResendingToken: _otpResendToken,
      onCodeSent: (verificationId) {
        if (mounted) {
          setState(() => _isSaving = false);
          _showOtpDialog(verificationId, formattedPhoneNumber,
              correlationId: corrId);
        }
      },
      onCodeSentWithToken: (verificationId, resendToken) {
        _otpResendToken = resendToken;
        if (mounted) {
          setState(() => _isSaving = false);
          _showOtpDialog(verificationId, formattedPhoneNumber,
              correlationId: corrId);
        }
      },
      onVerificationFailed: (error, friendlyMessage) {
        if (mounted) {
          setState(() => _isSaving = false);
          _showMessage(friendlyMessage, isError: true);
        }
      },
      onAutoVerified: (credential) async {
        // Auto-resolution on Android SMS receiver
        if (_isVerifyingOtp) return;
        _isVerifyingOtp = true;
        try {
          final saved = await _saveVerifiedPhone(credential, formattedPhoneNumber,
              correlationId: corrId);
          if (saved && mounted) {
            _completePhoneNumber = formattedPhoneNumber;
            await _updateProfile(formattedPhoneNumber, phoneJustVerified: true);
          }
        } catch (e) {
          _showMessage(FirebaseErrorHandler.getMessage(e), isError: true);
        } finally {
          _isVerifyingOtp = false;
          if (mounted) setState(() => _isSaving = false);
        }
      },
    );
  }

  void _showOtpDialog(String verificationId, String newPhoneNumber,
      {String? correlationId}) {
    final otpController = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    var activeVerificationId = verificationId;
    var isResending = false;
    String? dialogError;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: isDark ? AppColors.cardDark : AppColors.cardLight,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          title: Text(
            'Verify Phone Number',
            style: TextStyle(
              color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Enter the 6-digit OTP sent to $newPhoneNumber',
                style: TextStyle(
                  color: isDark
                      ? AppColors.textMainDark
                      : AppColors.textMainLight,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: otpController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                style: TextStyle(
                  color: isDark
                      ? AppColors.textMainDark
                      : AppColors.textMainLight,
                ),
                decoration: InputDecoration(
                  labelText: 'OTP',
                  labelStyle: TextStyle(
                    color: isDark
                        ? AppColors.textSubDark
                        : AppColors.textSubLight,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: isDark
                          ? AppColors.borderDark
                          : AppColors.borderLight,
                    ),
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: AppColors.primaryBrand,
                      width: 1,
                    ),
                  ),
                  counterText: '',
                ),
              ),
              if (dialogError != null) ...[
                const SizedBox(height: 10),
                Text(
                  dialogError!,
                  style: TextStyle(
                    color: Colors.red[400],
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: isResending
                      ? null
                      : () async {
                          setDialogState(() {
                            isResending = true;
                            dialogError = null;
                          });
                          await ref
                              .read(authControllerProvider.notifier)
                              .sendUpdatePhoneOtpWithCallback(
                                context: context,
                                phoneNumber: newPhoneNumber,
                                forceResendingToken: _otpResendToken,
                                correlationId: correlationId,
                                onCodeSent: (newVId) {
                                  activeVerificationId = newVId;
                                  if (dialogContext.mounted) {
                                    setDialogState(() => isResending = false);
                                  }
                                },
                                onCodeSentWithToken: (newVId, newToken) {
                                  activeVerificationId = newVId;
                                  _otpResendToken = newToken;
                                  if (dialogContext.mounted) {
                                    setDialogState(() => isResending = false);
                                  }
                                },
                                onVerificationFailed: (error, friendlyMessage) {
                                  if (dialogContext.mounted) {
                                    setDialogState(() {
                                      isResending = false;
                                      dialogError = friendlyMessage;
                                    });
                                  }
                                },
                                onAutoVerified: (credential) async {
                                  if (_isVerifyingOtp) return;
                                  _isVerifyingOtp = true;
                                  try {
                                    final saved = await _saveVerifiedPhone(
                                      credential,
                                      newPhoneNumber,
                                      correlationId: correlationId,
                                    );
                                    if (saved && mounted) {
                                      if (dialogContext.mounted) {
                                        Navigator.pop(dialogContext);
                                      }
                                      _completePhoneNumber = newPhoneNumber;
                                      await _updateProfile(
                                        newPhoneNumber,
                                        phoneJustVerified: true,
                                      );
                                    }
                                  } finally {
                                    _isVerifyingOtp = false;
                                  }
                                },
                              );
                        },
                  child: Text(isResending ? 'Sending...' : 'Resend OTP'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              style: TextButton.styleFrom(
                foregroundColor: isDark
                    ? AppColors.textSubDark
                    : AppColors.textSubLight,
              ),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (_isVerifyingOtp) return;
                final smsCode = otpController.text.trim();
                if (smsCode.length != 6) {
                  setDialogState(() {
                    dialogError = 'Enter the 6-digit code sent to your number.';
                  });
                  return;
                }
                setDialogState(() => dialogError = null);
                await _verifyOtp(
                  activeVerificationId,
                  smsCode,
                  newPhoneNumber,
                  correlationId: correlationId,
                  onError: (msg) {
                    if (dialogContext.mounted) {
                      setDialogState(() => dialogError = msg);
                    }
                  },
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryBrand,
                foregroundColor: Colors.white,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.zero,
                ),
              ),
              child: const Text('Verify'),
            ),
          ],
        ),
      ),
    ).whenComplete(otpController.dispose);
  }

  Future<bool> _saveVerifiedPhone(
    PhoneAuthCredential credential,
    String phoneNumber, {
    String? correlationId,
    void Function(String message)? onError,
  }) async {
    void reportError(String message) {
      if (onError != null) {
        onError(message);
      } else {
        _showMessage(message, isError: true);
      }
    }

    final corrId = correlationId ??
        OtpFlowDiagnostics.generateCorrelationId(
            OtpFlowDiagnostics.flowProfilePhoneUpdate);
    final authRepo = ref.read(authRepositoryProvider);
    var linkedOnAuth = false;
    final sw = Stopwatch()..start();

    try {
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: corrId,
        stage: OtpFlowDiagnostics.stageFirebaseVerificationStarted,
        status: OtpFlowDiagnostics.statusStarted,
        details: 'Updating phone number on currentUser',
      );
      await authRepo.updatePhoneNumber(credential);
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: corrId,
        stage: OtpFlowDiagnostics.stageFirebaseVerificationSucceeded,
        status: OtpFlowDiagnostics.statusSuccess,
        elapsedMs: sw.elapsedMilliseconds,
      );
      linkedOnAuth = true;
    } on FirebaseAuthException catch (e, st) {
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: corrId,
        stage: OtpFlowDiagnostics.stageFirebaseVerificationStarted,
        status: OtpFlowDiagnostics.statusFailure,
        error: e,
        stackTrace: st,
      );
      if (e.code == 'provider-already-linked') {
        linkedOnAuth = true;
      } else if (e.code == 'credential-already-in-use' ||
          e.code == 'phone-number-already-exists') {
        try {
          await authRepo.claimVerifiedPhone(phoneNumber);
          linkedOnAuth = true;
        } catch (claimError) {
          reportError(FirebaseErrorHandler.getMessage(claimError));
          return false;
        }
      } else {
        reportError(FirebaseErrorHandler.getMessage(e));
        return false;
      }
    } catch (e, st) {
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: corrId,
        stage: OtpFlowDiagnostics.stageFlowFailed,
        status: OtpFlowDiagnostics.statusFailure,
        error: e,
        stackTrace: st,
      );
      reportError(FirebaseErrorHandler.getMessage(e));
      return false;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: corrId,
        stage: OtpFlowDiagnostics.stageFlowFailed,
        status: OtpFlowDiagnostics.statusFailure,
        details: 'Session expired before number could be saved',
      );
      reportError(
        'Your session expired before the number could be saved. Please sign in and try again.',
      );
      return false;
    }

    try {
      if (!linkedOnAuth) {
        await authRepo.claimVerifiedPhone(phoneNumber);
      }
      await authRepo.syncPhoneToAccount(uid: uid, phoneNumber: phoneNumber);
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: corrId,
        stage: OtpFlowDiagnostics.stageDatabaseOperationCompleted,
        status: OtpFlowDiagnostics.statusSuccess,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } catch (e, st) {
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: corrId,
        stage: OtpFlowDiagnostics.stageFlowFailed,
        status: OtpFlowDiagnostics.statusFailure,
        error: e,
        stackTrace: st,
      );
      reportError(
        'The code was correct, but the mobile number could not be saved. Please try again.',
      );
      return false;
    }
    return true;
  }

  Future<void> _verifyOtp(
      String verificationId, String smsCode, String newPhoneNumber,
      {String? correlationId, void Function(String message)? onError}) async {
    if (_isVerifyingOtp) return;
    final activeCorrelationId = correlationId ??
        OtpFlowDiagnostics.generateCorrelationId(
            OtpFlowDiagnostics.flowProfilePhoneUpdate);
    OtpFlowDiagnostics.log(
      flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
      correlationId: activeCorrelationId,
      stage: OtpFlowDiagnostics.stageOtpSubmitStarted,
      status: OtpFlowDiagnostics.statusStarted,
      details: 'Phone: ${OtpFlowDiagnostics.maskPhone(newPhoneNumber)}',
    );

    final trimmedVId = verificationId.trim();
    final trimmedCode = smsCode.trim();

    if (trimmedVId.isEmpty || trimmedCode.length != 6) {
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: activeCorrelationId,
        stage: OtpFlowDiagnostics.stageFlowFailed,
        status: OtpFlowDiagnostics.statusFailure,
        details:
            'Validation failed: vIdLength=${trimmedVId.length}, codeLength=${trimmedCode.length}',
      );
      final msg = 'Enter the 6-digit code sent to your mobile number.';
      if (onError != null) {
        onError(msg);
      } else {
        _showMessage(msg, isError: true);
      }
      return;
    }

    OtpFlowDiagnostics.log(
      flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
      correlationId: activeCorrelationId,
      stage: OtpFlowDiagnostics.stageOtpValidationCompleted,
      status: OtpFlowDiagnostics.statusSuccess,
    );

    _isVerifyingOtp = true;
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: trimmedVId,
        smsCode: trimmedCode,
      );
      OtpFlowDiagnostics.log(
        flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
        correlationId: activeCorrelationId,
        stage: OtpFlowDiagnostics.stageFirebaseCredentialCreated,
        status: OtpFlowDiagnostics.statusSuccess,
      );
      final saved = await _saveVerifiedPhone(credential, newPhoneNumber,
          correlationId: activeCorrelationId, onError: onError);
      if (saved && mounted) {
        Navigator.pop(context);
        _completePhoneNumber = newPhoneNumber;
        await _updateProfile(newPhoneNumber, phoneJustVerified: true);
        OtpFlowDiagnostics.log(
          flowId: OtpFlowDiagnostics.flowProfilePhoneUpdate,
          correlationId: activeCorrelationId,
          stage: OtpFlowDiagnostics.stageFlowCompleted,
          status: OtpFlowDiagnostics.statusSuccess,
        );
      }
    } finally {
      _isVerifyingOtp = false;
    }
  }

  Future<void> _updateProfile(
    String? verifiedPhoneNumber, {
    bool phoneJustVerified = false,
  }) async {
    final currentCandidate = ref.read(candidateControllerProvider).value;
    if (currentCandidate == null) {
      _showMessage(
        'Your profile is still loading. Please wait a moment and try again.',
        isError: true,
      );
      return;
    }

    DateTime? parsedDob;
    if (_dobController.text.isNotEmpty) {
      try {
        final parts = _dobController.text.split('-');
        if (parts.length == 3) {
          parsedDob = DateTime(
            int.parse(parts[2]),
            int.parse(parts[1]),
            int.parse(parts[0]),
          );
        }
      } catch (e) {
        debugPrint('Error parsing DOB: $e');
      }
    }

    final finalPhone = verifiedPhoneNumber ??
        (_completePhoneNumber.isNotEmpty
            ? PhoneUtils.normalizeE164(_completePhoneNumber)
            : PhoneUtils.normalizeE164(_phoneController.text.trim()));

    // Update the candidate object with new values from controllers
    final updatedCandidate = currentCandidate.copyWith(
      firstName: _firstNameController.text.trim(),
      lastName: _lastNameController.text.trim(),
      phoneNumber: finalPhone, // Canonical E.164 number
      currentLocation: Address(
        city: _cityController.text.trim(),
        state: _stateController.text.trim(),
        country: _countryController.text.trim(),
      ),
      dob: parsedDob,
      gender: _selectedGender,
      nationality: _nationalityController.text.trim(),
      designation: _designationController.text.trim(),
      linkedinProfile: _linkedinController.text.trim(),
      languages: _languages,
      lastUpdated: DateTime.now(),
    );

    if (finalPhone.isEmpty || !PhoneUtils.isValidE164(finalPhone)) {
      _showMessage(
        'Mobile number is mandatory. Add it before saving your profile.',
        isError: true,
      );
      return;
    }

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      final existingNormalizedPhone =
          PhoneUtils.normalizeE164(currentCandidate.phoneNumber ?? '');
      if (uid != null &&
          (phoneJustVerified || existingNormalizedPhone != finalPhone)) {
        await ref.read(authRepositoryProvider).syncPhoneToAccount(
              uid: uid,
              phoneNumber: finalPhone,
            );
      }
      await ref
          .read(candidateControllerProvider.notifier)
          .updateProfileFields(
            updatedCandidate.uid,
            {
              'firstName': updatedCandidate.firstName,
              'lastName': updatedCandidate.lastName,
              'phoneNumber': updatedCandidate.phoneNumber,
              'phoneDigits': PhoneUtils.lastTenDigits(updatedCandidate.phoneNumber),
              'currentLocation': updatedCandidate.currentLocation?.toMap(),
              'dob': updatedCandidate.dob?.toIso8601String(),
              'gender': updatedCandidate.gender,
              'nationality': updatedCandidate.nationality,
              'designation': updatedCandidate.designation,
              'linkedinProfile': updatedCandidate.linkedinProfile,
              'languages': updatedCandidate.languages,
            },
            updatedCandidate: updatedCandidate,
          );
    } catch (e, st) {
      debugPrint('[EditProfileBasicScreen] _updateProfile failed: $e\n$st');
      _showMessage(FirebaseErrorHandler.getMessage(e), isError: true);
      return;
    }

    if (mounted) {
      if (context.canPop()) {
        context.pop();
      }
      _showMessage(
        phoneJustVerified
            ? 'Mobile number saved. You can now sign in with this number or your email.'
            : 'Profile saved.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark
          ? AppColors.backgroundDark
          : AppColors.surfaceLight,
      body: SafeArea(
        child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSection(
                      title: 'Personal Details',
                      icon: Icons.person_outline,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _buildTextField(
                                controller: _firstNameController,
                                label: 'First Name',
                                icon: Icons.person,
                                validator: (v) =>
                                    v?.isEmpty == true ? 'Required' : null,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _buildTextField(
                                controller: _lastNameController,
                                label: 'Last Name',
                                icon: Icons.person,
                                validator: (v) =>
                                    v?.isEmpty == true ? 'Required' : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildTextField(
                          controller: _emailController,
                          label: 'Email',
                          icon: Icons.email_outlined,
                          readOnly: true,
                          enabled: false,
                        ),
                        const SizedBox(height: 16),
                        IntlPhoneField(
                          controller: _phoneController,
                          decoration: InputDecoration(
                            labelText: 'Mobile Number *',
                            helperText:
                                'Mandatory. This number is used to sign in with OTP.',
                            helperMaxLines: 2,
                            labelStyle: TextStyle(
                              color: isDark
                                  ? AppColors.textSubDark
                                  : AppColors.textSubLight,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.zero,
                              borderSide: BorderSide(
                                color: isDark
                                    ? AppColors.borderDark
                                    : AppColors.borderLight,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.zero,
                              borderSide: BorderSide(
                                color: isDark
                                    ? AppColors.borderDark
                                    : AppColors.borderLight,
                              ),
                            ),
                            focusedBorder: const OutlineInputBorder(
                              borderRadius: BorderRadius.zero,
                              borderSide: BorderSide(
                                color: AppColors.primaryBrand,
                                width: 1,
                              ),
                            ),
                            counterText: '',
                          ),
                          initialCountryCode:
                              'IN', // Default, logic handles prepopulation
                          style: TextStyle(
                            color: isDark
                                ? AppColors.textMainDark
                                : AppColors.textMainLight,
                          ),
                          dropdownTextStyle: TextStyle(
                            color: isDark
                                ? AppColors.textMainDark
                                : AppColors.textMainLight,
                          ),
                          dropdownIcon: Icon(
                            Icons.arrow_drop_down,
                            color: isDark
                                ? AppColors.textMainDark
                                : AppColors.textMainLight,
                          ),
                          validator: (phone) {
                            if (phone == null || phone.number.trim().isEmpty) {
                              return 'Mobile number is required';
                            }
                            if (!phone.isValidNumber()) {
                              return 'Please enter a valid mobile number';
                            }
                            return null;
                          },
                          onChanged: (phone) {
                            _completePhoneNumber = phone.completeNumber;
                          },
                          onCountryChanged: (country) {
                            final digits =
                                _phoneController.text.replaceAll(RegExp(r'\D'), '');
                            if (digits.isNotEmpty) {
                              _completePhoneNumber = '+${country.dialCode}$digits';
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                        _buildDateField(),
                        const SizedBox(height: 16),
                        _buildGenderField(),
                        const SizedBox(height: 16),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Nationality',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? AppColors.textSubDark
                                    : AppColors.textSubLight,
                              ),
                            ),
                            const SizedBox(height: 8),
                            CSCPickerPlus(
                              showStates: false,
                              showCities: false,
                              flagState: CountryFlag.SHOW_IN_DROP_DOWN_ONLY,
                              dropdownDecoration: BoxDecoration(
                                borderRadius: BorderRadius.zero,
                                color: isDark
                                    ? AppColors.cardDark
                                    : AppColors.cardLight,
                                border: Border.all(
                                  color: isDark
                                      ? AppColors.borderDark
                                      : AppColors.borderLight,
                                ),
                              ),
                              disabledDropdownDecoration: BoxDecoration(
                                borderRadius: BorderRadius.zero,
                                color: isDark
                                    ? AppColors.backgroundDark
                                    : AppColors.surfaceLight,
                                border: Border.all(
                                  color: isDark
                                      ? AppColors.disabledDark
                                      : AppColors.disabledLight,
                                ),
                              ),
                              selectedItemStyle: TextStyle(
                                color: isDark
                                    ? AppColors.textMainDark
                                    : AppColors.textMainLight,
                                fontSize: 14,
                              ),
                              dropdownHeadingStyle: TextStyle(
                                color: isDark
                                    ? AppColors.textMainDark
                                    : AppColors.textMainLight,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                              dropdownItemStyle: TextStyle(
                                color: isDark
                                    ? AppColors.textMainDark
                                    : AppColors.textMainLight,
                                fontSize: 14,
                              ),
                              searchBarRadius: 0,
                              onCountryChanged: (value) {
                                setState(() {
                                  _nationalityController.text = value;
                                });
                              },
                              onStateChanged: (value) {},
                              onCityChanged: (value) {},
                              currentCountry:
                                  _nationalityController.text.isNotEmpty
                                  ? _nationalityController.text
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildTextField(
                          controller: _designationController,
                          label: 'Designation',
                          icon: Icons.work_outline,
                          hintText: 'e.g. Software Developer',
                        ),
                        const SizedBox(height: 16),
                        _buildTextField(
                          controller: _linkedinController,
                          label: 'LinkedIn Profile',
                          icon: Icons
                              .link, // or Icons.business derived for LinkedIn
                          hintText: 'e.g. https://linkedin.com/in/yourprofile',
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _buildSection(
                      title: 'Location',
                      icon: Icons.location_on_outlined,
                      children: [
                        _buildTextField(
                          controller: _cityController,
                          label: 'City',
                          icon: Icons.location_city,
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: _buildTextField(
                                controller: _stateController,
                                label: 'State',
                                icon: Icons.map_outlined,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _buildTextField(
                                controller: _countryController,
                                label: 'Country',
                                icon: Icons.public,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _buildSection(
                      title: 'Languages',
                      icon: Icons.language,
                      children: [
                        if (_languages.isEmpty)
                          Center(
                            child: Column(
                              children: [
                                Icon(
                                  Icons.translate,
                                  size: 48,
                                  color: isDark
                                      ? AppColors.disabledDark
                                      : AppColors.disabledLight,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'No languages added yet',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: isDark
                                        ? AppColors.textSubDark
                                        : AppColors.textSubLight,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _languages.entries.map((entry) {
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? AppColors.cardDark
                                      : AppColors.cardLight,
                                  borderRadius: BorderRadius.zero,
                                  border: Border.all(
                                    color: isDark
                                        ? AppColors.borderDark
                                        : AppColors.borderLight,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      entry.key.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? AppColors.textMainDark
                                            : AppColors.textMainLight,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      entry.value,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? AppColors.textSubDark
                                            : AppColors.textSubLight,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      onTap: () {
                                        setState(() {
                                          _languages.remove(entry.key);
                                        });
                                      },
                                      child: Icon(
                                        Icons.close,
                                        size: 16,
                                        color: isDark
                                            ? AppColors.textMainDark
                                            : AppColors.textMainLight,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: _showAddLanguageDialog,
                          icon: const Icon(Icons.add, size: 20),
                          label: const Text('Add Language'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark
                                ? AppColors.textMainDark
                                : AppColors.textMainLight,
                            side: BorderSide(
                              color: isDark
                                  ? AppColors.borderDark
                                  : AppColors.borderLight,
                              width: 1,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.zero,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isSaving ? null : _save,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryBrand,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.zero,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: _isSaving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'SAVE CHANGES',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.0,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : AppColors.cardLight,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: isDark
                    ? AppColors.textMainDark
                    : AppColors.textMainLight,
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                  color: isDark
                      ? AppColors.textMainDark
                      : AppColors.textMainLight,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          ...children,
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? Function(String?)? validator,
    bool readOnly = false,
    bool enabled = true,
    TextInputType? keyboardType,
    String? prefixText,
    String? hintText,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextFormField(
      controller: controller,
      style: TextStyle(
        color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        labelStyle: TextStyle(
          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
        ),
        hintStyle: TextStyle(
          color: isDark ? AppColors.disabledDark : AppColors.disabledLight,
        ),
        prefixIcon: Icon(
          icon,
          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
          size: 20,
        ),
        prefixText: prefixText,
        prefixStyle: TextStyle(
          color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: AppColors.primaryBrand, width: 1),
        ),
        filled: !enabled,
        fillColor: enabled
            ? null
            : (isDark ? AppColors.backgroundDark : AppColors.surfaceLight),
      ),
      validator: validator,
      readOnly: readOnly,
      enabled: enabled,
      keyboardType: keyboardType,
    );
  }

  Widget _buildDateField() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextFormField(
      controller: _dobController,
      inputFormatters: [_dobFormatter],
      keyboardType: TextInputType.number,
      style: TextStyle(
        color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
      ),
      decoration: InputDecoration(
        labelText: 'Date of Birth',
        hintText: 'DD-MM-YYYY',
        labelStyle: TextStyle(
          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
        ),
        hintStyle: TextStyle(
          color: isDark ? AppColors.disabledDark : AppColors.disabledLight,
        ),
        prefixIcon: Icon(
          Icons.calendar_today,
          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
          size: 20,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: AppColors.primaryBrand, width: 1),
        ),
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return null; // or 'Required' if mandatory
        }
        if (value.length != 10) {
          return 'Enter valid date (DD-MM-YYYY)';
        }
        try {
          final parts = value.split('-');
          final day = int.parse(parts[0]);
          final month = int.parse(parts[1]);
          final year = int.parse(parts[2]);

          if (day < 1 || day > 31) return 'Day must be 1-31';
          if (month < 1 || month > 12) return 'Month must be 1-12';
          if (year < 1950) return 'Year must be 1950 or later';

          final date = DateTime(year, month, day);
          // DateTime corrects overflow (e.g. Feb 30 -> Mar 2), so we must verify
          if (date.year != year || date.month != month || date.day != day) {
            return 'Invalid Date';
          }
          if (date.isAfter(DateTime.now())) {
            return 'Date cannot be in future';
          }
        } catch (e) {
          return 'Invalid Date format';
        }
        return null;
      },
    );
  }

  Widget _buildGenderField() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DropdownButtonFormField<String>(
      initialValue: _selectedGender,
      dropdownColor: isDark ? AppColors.cardDark : AppColors.cardLight,
      style: TextStyle(
        color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
      ),
      decoration: InputDecoration(
        labelText: 'Gender',
        labelStyle: TextStyle(
          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
        ),
        prefixIcon: Icon(
          Icons.wc,
          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
          size: 20,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: AppColors.primaryBrand, width: 1),
        ),
      ),
      items: _genderOptions
          .map((gender) => DropdownMenuItem(value: gender, child: Text(gender)))
          .toList(),
      onChanged: (value) {
        setState(() {
          _selectedGender = value;
        });
      },
    );
  }
}
