import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/vietqr_encoder.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/models/debt_simplification_model.dart';
import '../../data/repositories/debt_repository.dart';

/// Màn hình chức năng: TINH GIẢN NỢ CHÉO (Debt Simplification - Thuật toán Min-Cash-Flow)
/// Tự động rút gọn nợ đa bên và bù trừ nợ 2 chiều giữa tất cả các thành viên,
/// giảm thiểu tối đa số lần chuyển tiền trong nhóm/bạn bè.
class DebtSimplificationPage extends StatefulWidget {
  final String? groupId;
  final String? groupName;

  const DebtSimplificationPage({
    super.key,
    this.groupId,
    this.groupName,
  });

  @override
  State<DebtSimplificationPage> createState() => _DebtSimplificationPageState();
}

class _DebtSimplificationPageState extends State<DebtSimplificationPage> {
  final NumberFormat _currencyFormat = NumberFormat('#,###', 'vi_VN');
  late final DebtRepository _debtRepository;

  DebtSimplificationResultModel? _result;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _debtRepository = DebtRepository(dioClient: context.read<DioClient>());
    _loadSimplifiedDebts();
  }

  Future<void> _loadSimplifiedDebts() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await _debtRepository.getSimplifiedDebts(groupId: widget.groupId);
      if (!mounted) return;
      setState(() {
        _result = res;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Không thể tính toán kế hoạch tinh giản nợ. Vui lòng thử lại.';
        _isLoading = false;
      });
    }
  }

  // --- THAO TÁC NHẮC NỢ CHO NGƯỜI CẦN TRẢ TIỀN CHO TÔI ---
  void _onRemindDebtor(SimplifiedTransactionModel tx) {
    final authState = context.read<AuthBloc>().state;
    String myBankNo = '';
    String myBankName = '';
    String myBankBin = '970422';
    if (authState is Authenticated) {
      myBankNo = authState.user.bankAccountNo;
      myBankName = authState.user.bankAccountName;
      myBankBin = authState.user.bankBin.isNotEmpty ? authState.user.bankBin : '970422';
    }

    final shareMessage =
        'Chào ${tx.fromUserName},\n'
        'Theo kế hoạch tinh giản nợ ${widget.groupName != null ? 'của nhóm ${widget.groupName}' : 'Min-Cash-Flow'}, bạn có khoản thanh toán chuyển cho mình:\n'
        '👉 Số tiền: ${_currencyFormat.format(tx.amount)} đ\n'
        '👉 STK nhận: $myBankNo ($myBankName) - Ngân hàng MBBank (Mã BIN: $myBankBin)\n'
        '👉 Nội dung: BS TRANO\n'
        'Nhờ bạn chuyển khoản sớm giúp mình nhé! Cảm ơn bạn.';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.notifications_active_rounded, color: Color(0xFF6366F1), size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Nhắc nợ: ${tx.fromUserName}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Số tiền cần chuyển: ${_currencyFormat.format(tx.amount)} đ',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF16A34A)),
            ),
            const SizedBox(height: 14),
            // Nút 1: Bắn Push Notification qua Firebase FCM đến điện thoại người nợ
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Đang gửi thông báo nhắc nợ...'), duration: Duration(seconds: 1)),
                );
                final res = await _debtRepository.sendSimplifiedDebtReminder(
                  debtorId: tx.fromUserId,
                  amount: tx.amount,
                  groupName: widget.groupName,
                );
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(res.message),
                    backgroundColor: res.success ? AppColors.success : AppColors.error,
                  ),
                );
              },
              icon: const Icon(Icons.send_to_mobile_rounded, size: 18, color: Colors.white),
              label: const Text(
                'Bắn thông báo qua App',
                style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6366F1),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 10),
            // Nút 2: Chia sẻ qua Zalo / Tin nhắn / SMS
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                Share.share(shareMessage, subject: 'Nhắc nợ: ${tx.fromUserName}');
              },
              icon: const Icon(Icons.share_rounded, size: 18, color: Color(0xFF4F46E5)),
              label: const Text(
                'Chia sẻ qua Zalo / Tin nhắn',
                style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF4F46E5)),
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                side: const BorderSide(color: Color(0xFF6366F1)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showQrPaymentDialog(SimplifiedTransactionModel tx) {
    final authState = context.read<AuthBloc>().state;
    final currentUserId = (authState is Authenticated) ? authState.user.id : '';
    final isMeCreditor = currentUserId.isNotEmpty && tx.toUserId == currentUserId;
    final isMeDebtor = currentUserId.isNotEmpty && tx.fromUserId == currentUserId;

    final bankBin = tx.bankBin?.isNotEmpty == true ? tx.bankBin! : '970422';
    final bankAccountNo = tx.bankAccountNo?.isNotEmpty == true
        ? tx.bankAccountNo!
        : (tx.toUserPhone ?? '0912345678');
    final bankAccountName = tx.bankAccountName?.isNotEmpty == true
        ? tx.bankAccountName!
        : tx.toUserName.toUpperCase();
    final memo = 'BS TRANO';

    final qrPayload = VietQrEncoder.encode(
      bankBin: bankBin,
      accountNo: bankAccountNo,
      amount: tx.amount,
      memo: memo,
    );

    final title = isMeCreditor
        ? 'Mã QR thu tiền của bạn'
        : (isMeDebtor ? 'Chuyển khoản trả nợ' : 'Mã VietQR thanh toán');
    final themeColor = isMeCreditor
        ? const Color(0xFF16A34A)
        : (isMeDebtor ? const Color(0xFFDC2626) : const Color(0xFF6366F1));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isMeCreditor ? Icons.qr_code_2_rounded : Icons.payment_rounded,
                      color: themeColor,
                      size: 22,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      title,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: themeColor),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${tx.fromUserName}  ➔  ${tx.toUserName}',
                  style: const TextStyle(fontSize: 14, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_currencyFormat.format(tx.amount)} đ',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: themeColor),
                ),
                const SizedBox(height: 10),

                // Hộp giải thích rõ ngữ cảnh: Thu tiền hay Trả tiền
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isMeCreditor
                        ? const Color(0xFFDCFCE7)
                        : (isMeDebtor ? const Color(0xFFFEE2E2) : const Color(0xFFEEF2FF)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: isMeCreditor
                            ? const Color(0xFF16A34A)
                            : (isMeDebtor ? const Color(0xFFDC2626) : const Color(0xFF4F46E5)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isMeCreditor
                              ? 'Đây là mã QR tài khoản của bạn. Hãy đưa mã này cho ${tx.fromUserName} quét để nhận tiền về tài khoản!'
                              : (isMeDebtor
                                  ? 'Mở app ngân hàng của bạn quét mã này để chuyển khoản trả cho ${tx.toUserName}.'
                                  : 'Giao dịch bù trừ: ${tx.fromUserName} thanh toán cho ${tx.toUserName}.'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isMeCreditor
                                ? const Color(0xFF166534)
                                : (isMeDebtor ? const Color(0xFF991B1B) : const Color(0xFF3730A3)),
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: themeColor.withValues(alpha: 0.3), width: 1.5),
                  ),
                  child: QrImageView(
                    data: qrPayload,
                    version: QrVersions.auto,
                    size: 200,
                    backgroundColor: Colors.white,
                    eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: themeColor),
                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppColors.textPrimary),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      _buildCopyTile('Ngân hàng thụ hưởng:', 'MBBank (Mã BIN: $bankBin)'),
                      const SizedBox(height: 6),
                      _buildCopyTile('Số tài khoản nhận:', bankAccountNo),
                      const SizedBox(height: 6),
                      _buildCopyTile('Chủ tài khoản:', bankAccountName),
                      const SizedBox(height: 6),
                      _buildCopyTile('Số tiền chuyển:', '${_currencyFormat.format(tx.amount)} đ'),
                      const SizedBox(height: 6),
                      _buildCopyTile('Nội dung chuyển khoản:', memo),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (isMeCreditor) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _onRemindDebtor(tx);
                          },
                          icon: const Icon(Icons.notifications_active_rounded, size: 16),
                          label: const Text('Nhắc nợ ngay'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            foregroundColor: const Color(0xFF16A34A),
                            side: const BorderSide(color: Color(0xFF16A34A)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: themeColor,
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Đóng'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCopyTile(String title, String val) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(title, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: val));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Đã chép: $val'), duration: const Duration(seconds: 1)),
              );
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    val,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.copy_rounded, size: 14, color: Color(0xFF6366F1)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.groupName != null ? 'Tinh giản nợ: ${widget.groupName}' : 'Tinh giản nợ chéo';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadSimplifiedDebts,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF6366F1)))
          : _errorMessage != null
              ? _buildErrorView()
              : _result == null || _result!.transactions.isEmpty
                  ? _buildEmptyView()
                  : _buildContentView(),
    );
  }

  Widget _buildContentView() {
    final res = _result!;
    return RefreshIndicator(
      onRefresh: _loadSimplifiedDebts,
      color: const Color(0xFF6366F1),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          // 1. Thẻ Hero thống kê kết quả thuật toán Min-Cash-Flow
          _buildHeroStatsCard(res),
          const SizedBox(height: 12),

          // 2. Banner giải thích cơ chế
          _buildExplanationBanner(),
          const SizedBox(height: 14),

          // 3. Tiêu đề danh sách giao dịch
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Kế hoạch chuyển tiền tối ưu (${res.simplifiedTransactionsCount})',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Bù trừ xong 100%',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF16A34A)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // 4. Danh sách các giao dịch đã tinh giản
          ...res.transactions.map((tx) => _buildTransactionCard(tx)),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildHeroStatsCard(DebtSimplificationResultModel res) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withValues(alpha: 0.3),
            blurRadius: 12,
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
              const Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, color: Colors.amber, size: 18),
                  SizedBox(width: 6),
                  Text(
                    'THUẬT TOÁN MIN-CASH-FLOW',
                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Giảm ${res.savedTransactionsCount} lần CK!',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Ban đầu (Nợ chéo):', style: TextStyle(color: Color(0xFFC7D2FE), fontSize: 11)),
                    const SizedBox(height: 2),
                    Text(
                      '${res.originalTransactionsCount} giao dịch',
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '${_currencyFormat.format(res.originalTotalAmount)} đ',
                      style: const TextStyle(color: Color(0xFFE0E7FF), fontSize: 12),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 44, color: Colors.white.withValues(alpha: 0.25)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Sau tinh giản:', style: TextStyle(color: Color(0xFFBBF7D0), fontSize: 11)),
                    const SizedBox(height: 2),
                    Text(
                      '${res.simplifiedTransactionsCount} giao dịch',
                      style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '${_currencyFormat.format(res.simplifiedTotalAmount)} đ',
                      style: const TextStyle(color: Color(0xFFDCFCE7), fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExplanationBanner() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline_rounded, color: Color(0xFF6366F1), size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Thuật toán tự động cấn trừ 2 chiều và triệt tiêu nợ trung gian (A nợ B, B nợ C ➔ A chuyển thẳng C). Mọi người vẫn sòng phẳng 100% nhưng giảm tối đa số lần chuyển tiền!',
              style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransactionCard(SimplifiedTransactionModel tx) {
    final authState = context.read<AuthBloc>().state;
    final currentUserId = (authState is Authenticated) ? authState.user.id : '';
    final isMeCreditor = currentUserId.isNotEmpty && tx.toUserId == currentUserId;
    final isMeDebtor = currentUserId.isNotEmpty && tx.fromUserId == currentUserId;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isMeCreditor
              ? const Color(0xFF86EFAC)
              : (isMeDebtor ? const Color(0xFFFCA5A5) : const Color(0xFFE0E7FF)),
          width: (isMeCreditor || isMeDebtor) ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Badge chỉ báo vai trò: Bạn nhận / Bạn trả / Bù trừ
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isMeCreditor
                  ? const Color(0xFFDCFCE7)
                  : (isMeDebtor ? const Color(0xFFFEE2E2) : const Color(0xFFF1F5F9)),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isMeCreditor
                    ? const Color(0xFF86EFAC)
                    : (isMeDebtor ? const Color(0xFFFCA5A5) : const Color(0xFFCBD5E1)),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isMeCreditor ? Icons.south_west_rounded : (isMeDebtor ? Icons.north_east_rounded : Icons.swap_horiz_rounded),
                  size: 13,
                  color: isMeCreditor ? const Color(0xFF16A34A) : (isMeDebtor ? const Color(0xFFDC2626) : AppColors.textSecondary),
                ),
                const SizedBox(width: 4),
                Text(
                  isMeCreditor
                      ? 'Bạn nhận tiền từ ${tx.fromUserName}'
                      : (isMeDebtor ? 'Bạn cần trả cho ${tx.toUserName}' : 'Bù trừ giữa 2 thành viên'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isMeCreditor ? const Color(0xFF166534) : (isMeDebtor ? const Color(0xFF991B1B) : AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),

          Row(
            children: [
              // Người trả
              Expanded(
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: const Color(0xFFFEE2E2),
                      child: Text(
                        tx.fromUserName.isNotEmpty ? tx.fromUserName.substring(0, 1).toUpperCase() : '?',
                        style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Người trả', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                          Text(
                            tx.fromUserName,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Mũi tên chuyển khoản kèm số tiền
              Column(
                children: [
                  Text(
                    '${_currencyFormat.format(tx.amount)} đ',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: isMeCreditor
                          ? const Color(0xFF16A34A)
                          : (isMeDebtor ? const Color(0xFFDC2626) : const Color(0xFF4F46E5)),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: isMeCreditor
                        ? const Color(0xFF16A34A)
                        : (isMeDebtor ? const Color(0xFFDC2626) : const Color(0xFF6366F1)),
                    size: 18,
                  ),
                ],
              ),

              // Người nhận
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text('Người nhận', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                          Text(
                            tx.toUserName,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: const Color(0xFFDCFCE7),
                      child: Text(
                        tx.toUserName.isNotEmpty ? tx.toUserName.substring(0, 1).toUpperCase() : '?',
                        style: const TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),

          // Thanh công cụ: Mã QR thu tiền + Nút Nhắc nợ (hoặc Chuyển ngay + Chép STK)
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _showQrPaymentDialog(tx),
                  icon: Icon(
                    isMeCreditor ? Icons.qr_code_2_rounded : Icons.payment_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                  label: Text(
                    isMeCreditor
                        ? 'Mã QR thu tiền'
                        : (isMeDebtor ? 'Quét VietQR chuyển ngay' : 'Xem mã VietQR'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isMeCreditor
                        ? const Color(0xFF16A34A)
                        : (isMeDebtor ? const Color(0xFFDC2626) : const Color(0xFF4F46E5)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              if (isMeCreditor) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _onRemindDebtor(tx),
                  icon: const Icon(Icons.notifications_active_rounded, size: 15, color: Color(0xFF6366F1)),
                  label: const Text('Nhắc nợ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF6366F1))),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    side: const BorderSide(color: Color(0xFF6366F1)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ] else ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    final stk = tx.bankAccountNo ?? tx.toUserPhone ?? '';
                    if (stk.isNotEmpty) {
                      Clipboard.setData(ClipboardData(text: stk));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Đã sao chép STK: $stk'), duration: const Duration(seconds: 1)),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 14),
                  label: const Text('STK', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyView() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.celebration_rounded, size: 64, color: Color(0xFF10B981)),
          const SizedBox(height: 12),
          const Text(
            'Không có khoản nợ nào cần tinh giản!',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tất cả mọi người đã sòng phẳng hoặc chưa phát sinh nợ.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline_rounded, size: 54, color: AppColors.error),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'Đã có lỗi xảy ra',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadSimplifiedDebts,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Thử lại'),
            ),
          ],
        ),
      ),
    );
  }
}
