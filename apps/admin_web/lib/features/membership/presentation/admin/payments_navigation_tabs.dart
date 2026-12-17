import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

/// Reusable navigation tabs shared across Payments modules (Transactions,
/// Refund Requests, and Reconciliation) for strict visual and behavioral unity.
class PaymentsNavigationTabs extends StatelessWidget {
  const PaymentsNavigationTabs({
    super.key,
    required this.selectedMode,
    required this.onSelectMode,
    this.pendingRefundsCount,
    this.reconciliationCount,
  });

  /// The active tab label: 'Transactions', 'Refund Requests', or 'Reconciliation'.
  final String selectedMode;
  final ValueChanged<String> onSelectMode;
  final int? pendingRefundsCount;
  final int? reconciliationCount;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _tabButton(
            icon: Icons.receipt_long_rounded,
            label: 'Transactions',
            selected: selectedMode == 'Transactions',
            onTap: () => onSelectMode('Transactions'),
          ),
          const SizedBox(width: 8),
          _tabButton(
            icon: Icons.assignment_return_rounded,
            label: 'Refund Requests',
            badgeCount: pendingRefundsCount,
            badgeColor: AppColors.danger,
            selected: selectedMode == 'Refund Requests',
            onTap: () => onSelectMode('Refund Requests'),
          ),
          const SizedBox(width: 8),
          _tabButton(
            icon: Icons.troubleshoot_rounded,
            label: 'Reconciliation',
            badgeCount: reconciliationCount,
            badgeColor: const Color(0xFFE65100),
            selected: selectedMode == 'Reconciliation',
            onTap: () => onSelectMode('Reconciliation'),
          ),
        ],
      ),
    );
  }

  Widget _tabButton({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    int? badgeCount,
    Color? badgeColor,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.12)
              : AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.hairline,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? AppColors.primary : AppColors.inkSoft,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? AppColors.primary : AppColors.ink,
              ),
            ),
            if (badgeCount != null && badgeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color:
                      (badgeColor ?? AppColors.primary).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$badgeCount',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: badgeColor ?? AppColors.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
