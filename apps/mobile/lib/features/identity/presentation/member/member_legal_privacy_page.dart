import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

typedef MemberComplianceCall = Future<Map<String, dynamic>> Function(
    String action, Map<String, dynamic> input);

const _names = {
  'terms': 'Terms & Conditions',
  'privacy': 'Privacy Policy',
  'health': 'Health Disclaimer',
};

IconData _kindIcon(String? kind) {
  switch (kind) {
    case 'terms':
      return Icons.gavel_rounded;
    case 'privacy':
      return Icons.shield_outlined;
    case 'health':
      return Icons.health_and_safety_outlined;
    default:
      return Icons.description_outlined;
  }
}

Color _kindIconColor(String? kind) {
  switch (kind) {
    case 'terms':
      return AppColors.primary;
    case 'privacy':
      return const Color(0xFF2563EB); // Indigo/blue
    case 'health':
      return const Color(0xFF059669); // Emerald
    default:
      return AppColors.inkSoft;
  }
}

Color _kindBgColor(String? kind) {
  switch (kind) {
    case 'terms':
      return AppColors.primaryTint;
    case 'privacy':
      return const Color(0xFFEFF6FF);
    case 'health':
      return const Color(0xFFECFDF5);
    default:
      return AppColors.surfaceAlt;
  }
}

class MemberComplianceGate extends StatefulWidget {
  const MemberComplianceGate({
    super.key,
    required this.call,
    required this.child,
    required this.accountSettings,
    required this.onSignOut,
  });

  final MemberComplianceCall call;
  final Widget child;
  final WidgetBuilder accountSettings;
  final VoidCallback onSignOut;

  @override
  State<MemberComplianceGate> createState() => _MemberComplianceGateState();
}

class _MemberComplianceGateState extends State<MemberComplianceGate>
    with WidgetsBindingObserver {
  late final _controller = _LegalController(widget.call)..load();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (_, __) {
          if (_controller.loaded && !_controller.hasRequired) {
            return widget.child;
          }
          if (!_controller.loaded && _controller.error == null) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Checking policy status',
                ),
              ),
            );
          }
          return _LegalPage(
            controller: _controller,
            requiredOnly: true,
            accountSettings: widget.accountSettings,
            onSignOut: widget.onSignOut,
          );
        },
      );
}

class MemberLegalPrivacyPage extends StatefulWidget {
  const MemberLegalPrivacyPage({super.key, required this.call});

  final MemberComplianceCall call;

  @override
  State<MemberLegalPrivacyPage> createState() => _MemberLegalPrivacyPageState();
}

class _MemberLegalPrivacyPageState extends State<MemberLegalPrivacyPage> {
  late final _controller = _LegalController(widget.call)..load();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (_, __) => _LegalPage(controller: _controller),
      );
}

class _LegalController extends ChangeNotifier {
  _LegalController(this.call);

  final MemberComplianceCall call;
  List<Map<String, dynamic>> documents = const [];
  bool loaded = false, busy = false, _disposed = false;
  String? error;

  bool get hasRequired =>
      documents.any((doc) => doc['requiresConsent'] == true);

  Future<void> load() => _run(_fetch);

  Future<void> accept(Map<String, dynamic> doc) => _run(() async {
        await call('accept', {
          'agreed': true,
          'documents': [
            {'kind': doc['kind'], 'revision': doc['revision']}
          ]
        });
        await _fetch();
      });

  Future<void> _fetch() async {
    final response = await call('memberOverview', {});
    if (_disposed) return;
    documents = (response['documents'] as List)
        .map((doc) => Map<String, dynamic>.from(doc as Map))
        .toList(growable: false);
    loaded = true;
  }

  Future<void> _run(Future<void> Function() work) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await work();
    } catch (_) {
      error = 'Could not verify your documents. Refresh before trying again.';
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _LegalPage extends StatefulWidget {
  const _LegalPage({
    required this.controller,
    this.requiredOnly = false,
    this.accountSettings,
    this.onSignOut,
  });

  final _LegalController controller;
  final bool requiredOnly;
  final WidgetBuilder? accountSettings;
  final VoidCallback? onSignOut;

  @override
  State<_LegalPage> createState() => _LegalPageState();
}

class _LegalPageState extends State<_LegalPage> {
  final Set<String> _acceptedInSession = <String>{};

  bool _isDocAgreed(Map<String, dynamic> doc) {
    final kind = doc['kind'] as String?;
    if (kind != null && _acceptedInSession.contains(kind)) return true;
    return doc['requiresConsent'] != true && doc['acceptedVersion'] != null;
  }

  Future<void> _review(BuildContext context, Map<String, dynamic> doc) async {
    final canAccept = doc['requiresConsent'] == true ||
        doc['acceptedVersion'] != doc['version'];
    final agreed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
          builder: (_) => _LegalReview(doc: doc, canAccept: canAccept)),
    );
    if (agreed == true && context.mounted) {
      final kind = doc['kind'] as String?;
      if (kind != null) {
        setState(() {
          _acceptedInSession.add(kind);
        });
      }
      await widget.controller.accept(doc);
    }
  }

  @override
  Widget build(BuildContext context) {
    final checkUnavailable = widget.requiredOnly && !widget.controller.loaded;
    final visible = widget.controller.documents.where((doc) {
      if (!widget.requiredOnly) return true;
      return doc['requiresConsent'] == true ||
          _acceptedInSession.contains(doc['kind']);
    }).toList();

    final theme = Theme.of(context);
    final totalRequired = widget.controller.documents
        .where((doc) =>
            doc['requiresConsent'] == true ||
            _acceptedInSession.contains(doc['kind']))
        .length;
    final completedRequired = widget.controller.documents
        .where((doc) => _isDocAgreed(doc))
        .length;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(
          checkUnavailable
              ? 'Policy check unavailable'
              : widget.requiredOnly
                  ? 'Review policies'
                  : 'Legal & Privacy',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
            letterSpacing: -0.3,
          ),
        ),
        automaticallyImplyLeading: !widget.requiredOnly,
        backgroundColor: AppColors.bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          if (!checkUnavailable)
            IconButton(
              tooltip: 'Refresh documents',
              onPressed:
                  widget.controller.busy ? null : widget.controller.load,
              icon: const Icon(Icons.refresh_rounded, color: AppColors.ink),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                if (widget.controller.busy)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(4)),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        backgroundColor: AppColors.primaryTint,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(AppColors.primary),
                      ),
                    ),
                  ),
                if (widget.requiredOnly && widget.controller.hasRequired)
                  _buildHeroCard(theme, totalRequired, completedRequired),
                if (widget.controller.error case final error?)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.dangerTint,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: AppColors.danger.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            color: AppColors.danger, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            error,
                            style: const TextStyle(
                              color: AppColors.danger,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (checkUnavailable)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: widget.controller.load,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Retry policy check'),
                      ),
                    ),
                  ),
                if (widget.controller.loaded && visible.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 40, horizontal: 20),
                    alignment: Alignment.center,
                    child: const Column(
                      children: [
                        Icon(Icons.check_circle_outline_rounded,
                            size: 48, color: AppColors.success),
                        SizedBox(height: 12),
                        Text(
                          'All policies up to date',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'No published documents to review.',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                for (final doc in visible) _buildDocCard(context, doc),
                if (widget.accountSettings != null ||
                    widget.onSignOut != null) ...[
                  const SizedBox(height: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.accountSettings != null)
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                vertical: 12, horizontal: 16),
                            side: const BorderSide(
                                color: AppColors.hairline, width: 1.2),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            backgroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: widget.accountSettings!),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.settings_outlined,
                                  size: 17, color: AppColors.ink),
                              SizedBox(width: 8),
                              Text(
                                'Account settings',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (widget.accountSettings != null &&
                          widget.onSignOut != null)
                        const SizedBox(height: 8),
                      if (widget.onSignOut != null)
                        Center(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.inkSoft,
                              padding: const EdgeInsets.symmetric(
                                  vertical: 8, horizontal: 16),
                            ),
                            onPressed: widget.onSignOut,
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.logout_rounded,
                                    size: 16, color: AppColors.inkSoft),
                                SizedBox(width: 6),
                                Text(
                                  'Sign out',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroCard(
      ThemeData theme, int totalRequired, int completedCount) {
    final progress = totalRequired > 0
        ? (completedCount / totalRequired).clamp(0.0, 1.0)
        : 0.0;
    final remaining = (totalRequired - completedCount).clamp(0, totalRequired);

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFBF9FF),
            Color(0xFFF2ECFC),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.15),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.primary, AppColors.primaryDark],
                  ),
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.25),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.policy_outlined,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              if (totalRequired > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                  decoration: BoxDecoration(
                    color: remaining > 0
                        ? const Color(0xFFFFF4E5)
                        : const Color(0xFFE8F7ED),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: remaining > 0
                          ? const Color(0xFFFFE3B8)
                          : const Color(0xFFC6ECCF),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        remaining > 0
                            ? Icons.pending_actions_rounded
                            : Icons.check_circle_rounded,
                        size: 13,
                        color: remaining > 0
                            ? const Color(0xFFD97706)
                            : const Color(0xFF16A34A),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        remaining > 0 ? '$remaining required' : 'All agreed',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: remaining > 0
                              ? const Color(0xFFD97706)
                              : const Color(0xFF16A34A),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Review and agree to continue',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Open each required document and confirm your choice.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: AppColors.inkSoft,
            ),
          ),
          if (totalRequired > 1) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: AppColors.primaryTint,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(AppColors.primary),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '$completedCount of $totalRequired policies agreed',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.inkSoft,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDocCard(BuildContext context, Map<String, dynamic> doc) {
    final kind = doc['kind'] as String?;
    final title = _names[kind] ?? 'Policy';
    final rawVersion = doc['version']?.toString() ?? '1.0';
    final version = rawVersion.startsWith('v') ? rawVersion : 'v$rawVersion';
    final agreed = _isDocAgreed(doc);
    final isRequired = doc['requiresConsent'] == true && !agreed;
    final acceptedVer = doc['acceptedVersion']?.toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: agreed
              ? const Color(0xFFBBF7D0)
              : isRequired
                  ? AppColors.primary.withValues(alpha: 0.22)
                  : AppColors.hairline,
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.ink.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: widget.controller.busy ? null : () => _review(context, doc),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Kind Icon Squircle
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _kindBgColor(kind),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _kindIcon(kind),
                    color: _kindIconColor(kind),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                // Title & Version / Status
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              version,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkSoft,
                              ),
                            ),
                          ),
                          if (agreed)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F7ED),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: const Color(0xFFC6ECCF)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    size: 12,
                                    color: Color(0xFF16A34A),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    acceptedVer != null
                                        ? 'Agreed ($acceptedVer)'
                                        : 'Agreed',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF16A34A),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (isRequired)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF4E5),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: const Color(0xFFFFE3B8)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.error_outline_rounded,
                                    size: 12,
                                    color: Color(0xFFD97706),
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Action required',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFD97706),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (agreed)
                  Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(
                      color: Color(0xFFE8F7ED),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: Color(0xFF16A34A),
                    ),
                  )
                else
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceAlt.withValues(alpha: 0.8),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppColors.inkSoft,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LegalReview extends StatefulWidget {
  const _LegalReview({required this.doc, required this.canAccept});

  final Map<String, dynamic> doc;
  final bool canAccept;

  @override
  State<_LegalReview> createState() => _LegalReviewState();
}

class _LegalReviewState extends State<_LegalReview> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    final kind = widget.doc['kind'] as String?;
    final title = _names[kind] ?? 'Policy';
    final rawVersion = widget.doc['version']?.toString() ?? '1.0';
    final version = rawVersion.startsWith('v') ? rawVersion : 'v$rawVersion';

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text(
          'Document',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
            letterSpacing: -0.3,
          ),
        ),
        backgroundColor: AppColors.bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  version,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _kindBgColor(kind),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        _kindIcon(kind),
                        color: _kindIconColor(kind),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                  letterSpacing: -0.4,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Version $version',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.hairline),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.ink.withValues(alpha: 0.02),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: SelectableText(
                    widget.doc['text'] as String,
                    style: const TextStyle(
                      fontSize: 14.5,
                      height: 1.6,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                if (widget.canAccept) ...[
                  const SizedBox(height: 16),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: CheckboxListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 4),
                      activeColor: AppColors.primary,
                      checkColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      value: _checked,
                      onChanged: (value) =>
                          setState(() => _checked = value == true),
                      title: Text(
                        'I have read and agree to $title ${widget.doc['version']}.',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor:
                          AppColors.primary.withValues(alpha: 0.35),
                      disabledForegroundColor: Colors.white.withValues(alpha: 0.8),
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _checked
                        ? () => Navigator.pop(context, true)
                        : null,
                    child: const Text(
                      'Confirm agreement',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
