import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../approvals/approval_detail_page.dart';
import '../kds/kds_page.dart';
import '../proposals/proposal_detail_page.dart';
import '../roster/roster_page.dart';
import 'mark_read_on_open.dart';

class NotificationTap {
  const NotificationTap(this.type, this.id);
  final String type;
  final String id;
}

/// Ketukan notifikasi yang menunggu dibuka oleh cangkang aplikasi.
class NotificationTapNotifier extends Notifier<NotificationTap?> {
  @override
  NotificationTap? build() => null;
  void set(NotificationTap? v) => state = v;
}

final notificationTapProvider =
    NotifierProvider<NotificationTapNotifier, NotificationTap?>(
      NotificationTapNotifier.new,
    );

void openNotificationTarget(BuildContext context, NotificationTap tap) {
  final page = notificationPage(tap);
  if (page == null) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => page));
}

/// Halaman tujuan sebuah notifikasi (null = tidak ada halaman khusus).
Widget? notificationPage(NotificationTap tap) {
  return switch (tap.type) {
    'approval' => ApprovalDetailPage(approvalId: tap.id),
    'proposal' => ProposalDetailPage(proposalId: tap.id),
    'roster' => const RosterPage(),
    'order' => const MarkReadOnOpen(type: 'order', child: KdsPage()),
    'order_ready' => const MarkReadOnOpen(
      type: 'order_ready',
      child: KdsPage(),
    ),
    _ => null,
  };
}
