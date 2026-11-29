import 'package:flutter/material.dart';

import '../portal_access.dart';
import '../theme.dart';

class PortalSelectionScreen extends StatelessWidget {
  final ValueChanged<Portal> onSelected;
  const PortalSelectionScreen({super.key, required this.onSelected});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: kBg,
        body: SafeArea(
          child: LayoutBuilder(builder: (context, constraints) {
            final compact = constraints.maxWidth < 600;
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 16 : 32,
                vertical: compact ? 20 : 36,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(DmRadius.dialog),
                    child: Material(
                      color: kSurface,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: EdgeInsets.all(compact ? 22 : 28),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [kMaroonDark, kBrandRedLight],
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: .14),
                                      borderRadius: BorderRadius.circular(11),
                                      border: Border.all(
                                        color:
                                            Colors.white.withValues(alpha: .2),
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: const Icon(Icons.apartment_outlined,
                                        color: Color(0xFFFFB3C6), size: 22),
                                  ),
                                  const SizedBox(width: 11),
                                  const Text('DormEase',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 19,
                                        fontWeight: FontWeight.w700,
                                      )),
                                ]),
                                SizedBox(height: compact ? 22 : 28),
                                Text('Choose your portal',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontSize: compact ? 24 : 28,
                                        )),
                                const SizedBox(height: 7),
                                Text(
                                  'Sign in to the space that matches your role at DormEase.',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: .84),
                                    fontSize: 14,
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.all(compact ? 18 : 24),
                            child: Column(
                              children: [
                                _PortalCard(
                                  icon: Icons.home_work_outlined,
                                  title: 'Tenant Portal',
                                  subtitle: 'Manage your stay with DormEase.',
                                  detail:
                                      'View your room, payments, announcements, and requests.',
                                  onTap: () => onSelected(Portal.tenant),
                                ),
                                const SizedBox(height: 12),
                                _PortalCard(
                                  icon: Icons.handyman_outlined,
                                  title: 'Staff Portal',
                                  subtitle: 'Your work starts here.',
                                  detail:
                                      'Manage assigned maintenance work and dorm updates.',
                                  onTap: () => onSelected(Portal.staff),
                                ),
                                const SizedBox(height: 18),
                                const Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.verified_user_outlined,
                                        size: 16, color: kTextSecondary),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Your account permissions are verified when you sign in.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            color: kTextSecondary,
                                            fontSize: 12.5,
                                            height: 1.4),
                                      ),
                                    ),
                                  ],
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
          }),
        ),
      );
}

class _PortalCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String detail;
  final VoidCallback onTap;

  const _PortalCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            constraints: const BoxConstraints(minHeight: 126),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: kBorder),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D821D2A),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: kBrandTint,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: kMaroon, size: 25),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(subtitle,
                        style: const TextStyle(
                            color: kTextSecondary,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(detail,
                        style: const TextStyle(
                            color: kTextSecondary, height: 1.35)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.arrow_forward_ios_rounded,
                  size: 17, color: kMaroon),
            ]),
          ),
        ),
      );
}
