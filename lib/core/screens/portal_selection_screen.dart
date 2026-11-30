import 'package:flutter/material.dart';

import '../portal_access.dart';
import '../theme.dart';
import '../widgets.dart';

class PortalSelectionScreen extends StatelessWidget {
  final ValueChanged<Portal> onSelected;
  const PortalSelectionScreen({super.key, required this.onSelected});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: kBg,
        body: SafeArea(
          child: LayoutBuilder(builder: (context, constraints) {
            final compact = constraints.maxWidth < 420;
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 16 : 24,
                vertical: compact ? 20 : 32,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - (compact ? 40 : 64))
                      .clamp(0.0, double.infinity),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _BrandHeader(compact: compact),
                        SizedBox(height: compact ? 18 : 22),
                        _PortalRoleCard(
                          badge: 'RESIDENT',
                          badgeBg: kBrandTint,
                          badgeFg: kMaroon,
                          icon: Icons.home_work_outlined,
                          iconBg: kBrandTint,
                          iconFg: kMaroon,
                          accentBorder: const Color(0xFFF3D0D8),
                          title: 'Tenant Portal',
                          description:
                              'View your room, monthly bills, announcements, and maintenance requests.',
                          onTap: () => onSelected(Portal.tenant),
                        ),
                        const SizedBox(height: 12),
                        _PortalRoleCard(
                          badge: 'OPERATIONS',
                          badgeBg: const Color(0xFFEEF2F6),
                          badgeFg: const Color(0xFF334155),
                          icon: Icons.handyman_outlined,
                          iconBg: const Color(0xFFF1F5F9),
                          iconFg: const Color(0xFF334155),
                          accentBorder: const Color(0xFFE2E8F0),
                          title: 'Staff Portal',
                          description:
                              'Manage assigned maintenance tickets, work updates, and dorm notices.',
                          onTap: () => onSelected(Portal.staff),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .72),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: kBorder),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.verified_user_outlined,
                                  size: 16, color: kTextSecondary),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Your account permissions are verified when you sign in.',
                                  style: TextStyle(
                                    color: kTextSecondary,
                                    fontSize: 12,
                                    height: 1.35,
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
            );
          }),
        ),
      );
}

class _BrandHeader extends StatelessWidget {
  final bool compact;
  const _BrandHeader({required this.compact});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(compact ? 20 : 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kMaroonDark, kBrandRedLight],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F4A1226),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              DormEaseBrand(iconSize: 28, onDark: true),
            ],
          ),
          SizedBox(height: compact ? 18 : 22),
          Text(
            'Choose your portal',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontSize: compact ? 22 : 25,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            'Sign in to the space that matches your role at DormEase.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: .86),
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _PortalRoleCard extends StatelessWidget {
  final String badge;
  final Color badgeBg;
  final Color badgeFg;
  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final Color accentBorder;
  final String title;
  final String description;
  final VoidCallback onTap;

  const _PortalRoleCard({
    required this.badge,
    required this.badgeBg,
    required this.badgeFg,
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.accentBorder,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kSurface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accentBorder),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A1F2937),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: iconFg, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badge,
                        style: TextStyle(
                          color: badgeFg,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      style: const TextStyle(
                        color: kTextPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: const TextStyle(
                        color: kTextSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 17,
                  color: badgeFg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
