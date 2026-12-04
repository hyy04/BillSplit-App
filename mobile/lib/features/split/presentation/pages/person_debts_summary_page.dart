import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:go_router/go_router.dart';

import 'package:intl/intl.dart';

import 'package:qr_flutter/qr_flutter.dart';

import 'package:share_plus/share_plus.dart';



import '../../../../core/network/dio_client.dart';

import '../../../../core/theme/app_theme.dart';

import '../../../../core/utils/vietqr_encoder.dart';

import '../../../auth/presentation/bloc/auth_bloc.dart';

import '../../data/models/debt_detail_model.dart';

import '../../data/models/person_debt_summary_model.dart';

import '../../data/repositories/debt_repository.dart';



/// Màn hình chức năng: SỔ NỢ GỘP THEO TỪNG NGƯỜI (Aggregated Debts by Person)

/// Hỗ trợ cả 2 chiều:

/// 1. "Cần thu": Mọi người đang nợ bạn (asCreditor = true) -> Tạo QR nhận tiền, nhắc nợ, gạch nợ.

/// 2. "Cần trả": Bạn đang nợ người khác (asCreditor = false) -> Quét VietQR trả nợ, sao chép STK chủ nợ.

class PersonDebtsSummaryPage extends StatefulWidget {

  final bool initialAsCreditor;



  const PersonDebtsSummaryPage({

    super.key,

    this.initialAsCreditor = true,

  });



  @override

  State<PersonDebtsSummaryPage> createState() => _PersonDebtsSummaryPageState();

}



class _PersonDebtsSummaryPageState extends State<PersonDebtsSummaryPage> {

  final NumberFormat _currencyFormat = NumberFormat('#,###', 'vi_VN');

  final DateFormat _dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  final TextEditingController _searchController = TextEditingController();



  late final DebtRepository _debtRepository;

  List<PersonDebtSummaryModel> _allPersons = [];

  List<PersonDebtSummaryModel> _filteredPersons = [];



  late bool _asCreditor;

  bool _isLoading = true;

  String? _errorMessage;

  String _selectedFilter = 'all'; // 'all', 'pending', 'settled'



  // Quản lý trạng thái mở rộng (expand) của từng person card

  final Set<String> _expandedPersonKeys = {};



  @override

  void initState() {

    super.initState();

    _asCreditor = widget.initialAsCreditor;

    _debtRepository = DebtRepository(dioClient: context.read<DioClient>());

    _loadAggregatedDebts();

    _searchController.addListener(_applyFilter);

  }



  @override

  void dispose() {

    _searchController.dispose();

    super.dispose();

  }



  Future<void> _loadAggregatedDebts() async {

    setState(() {

      _isLoading = true;

      _errorMessage = null;

    });



    try {

      final list = await _debtRepository.getDebtsGroupedByPerson(asCreditor: _asCreditor);

      if (!mounted) return;

      setState(() {

        _allPersons = list;

        _isLoading = false;

      });

      _applyFilter();

    } catch (e) {

      if (!mounted) return;

      setState(() {

        _errorMessage = 'Không thể tải dữ liệu sổ nợ gộp. Vui lòng thử lại.';

        _isLoading = false;

      });

    }

  }



  void _applyFilter() {

    final query = _searchController.text.trim().toLowerCase();



    setState(() {

      _filteredPersons = _allPersons.where((p) {

        // Lọc theo từ khóa tìm kiếm

        final matchName = p.debtorName.toLowerCase().contains(query);

        final matchPhone = (p.phoneNumber ?? '').toLowerCase().contains(query);

        final matchSearch = query.isEmpty || matchName || matchPhone;



        // Lọc theo tab trạng thái

        if (!matchSearch) return false;

        if (_selectedFilter == 'pending') {

          return p.hasPendingDebts;

        } else if (_selectedFilter == 'settled') {

          return p.isFullySettled;

        }

        return true;

      }).toList();

    });

  }



  double get _totalPendingAll {

    return _allPersons.fold(0.0, (sum, p) => sum + p.totalPendingAmount);

  }



  int get _totalPendingDebtorsCount {

    return _allPersons.where((p) => p.hasPendingDebts).length;

  }



  String _getPersonKey(PersonDebtSummaryModel person) {

    return person.debtorId ?? 'custom_${person.debtorName}';

  }



  void _toggleExpand(String key) {

    setState(() {

      if (_expandedPersonKeys.contains(key)) {

        _expandedPersonKeys.remove(key);

      } else {

        _expandedPersonKeys.add(key);

      }

    });

  }



  // --- THAO TÁC 1: XÁC NHẬN GẠCH NỢ TỪNG BILL LẺ (CHỈ CHỦ NỢ) ---

  Future<void> _onSettleSingleDebt(DebtDetailModel debt) async {

    final confirm = await showDialog<bool>(

      context: context,

      builder: (ctx) => AlertDialog(

        backgroundColor: AppColors.surface,

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),

        title: const Text('Xác nhận đã nhận tiền?'),

        content: Text(

          'Đánh dấu khoản nợ "${debt.expenseTitle}" (${_currencyFormat.format(debt.amount)} đ) của "${debt.debtorName}" là đã thanh toán?',

          style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),

        ),

        actions: [

          TextButton(

            onPressed: () => Navigator.pop(ctx, false),

            child: const Text('Hủy', style: TextStyle(color: AppColors.textSecondary)),

          ),

          ElevatedButton(

            onPressed: () => Navigator.pop(ctx, true),

            child: const Text('Xác nhận gạch nợ'),

          ),

        ],

      ),

    );



    if (confirm != true || !mounted) return;



    final result = await _debtRepository.manualSettle(debt.id);

    if (!mounted) return;



    ScaffoldMessenger.of(context).showSnackBar(

      SnackBar(

        content: Text(result.message),

        backgroundColor: result.success ? AppColors.success : AppColors.error,

      ),

    );



    if (result.success) {

      _loadAggregatedDebts();

    }

  }



  // --- THAO TÁC 2: XÁC NHẬN GẠCH NỢ TOÀN BỘ BILL CỘNG DỒN CỦA 1 NGƯỜI (CHỈ CHỦ NỢ) ---

  Future<void> _onSettleAllDebtsForPerson(PersonDebtSummaryModel person) async {

    final pendingDebts = person.pendingDebts;

    if (pendingDebts.isEmpty) return;



    final confirm = await showDialog<bool>(

      context: context,

      builder: (ctx) => AlertDialog(

        backgroundColor: AppColors.surface,

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),

        title: const Text('Gạch nợ toàn bộ (Cộng dồn)?'),

        content: Text(

          'Xác nhận "${person.debtorName}" đã thanh toán gộp toàn bộ ${pendingDebts.length} bill với tổng số tiền ${_currencyFormat.format(person.totalPendingAmount)} đ?',

          style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),

        ),

        actions: [

          TextButton(

            onPressed: () => Navigator.pop(ctx, false),

            child: const Text('Hủy', style: TextStyle(color: AppColors.textSecondary)),

          ),

          ElevatedButton(

            onPressed: () => Navigator.pop(ctx, true),

            style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),

            child: const Text('Xác nhận đã trả hết'),

          ),

        ],

      ),

    );



    if (confirm != true || !mounted) return;



    final ids = pendingDebts.map((d) => d.id).toList();

    final result = await _debtRepository.settleMultipleDebts(ids);

    if (!mounted) return;



    ScaffoldMessenger.of(context).showSnackBar(

      SnackBar(

        content: Text(result.message),

        backgroundColor: result.success ? AppColors.success : AppColors.error,

      ),

    );



    if (result.success) {

      _loadAggregatedDebts();

    }

  }



  // --- THAO TÁC 3: HIỂN THỊ MÃ VIETQR GỘP ĐỂ NHẬN TIỀN (KHI MÌNH LÀ CHỦ NỢ) ---

  void _showAggregatedQrDialog(PersonDebtSummaryModel person) {

    final authState = context.read<AuthBloc>().state;

    String bankBin = '970422'; // Mặc định MBBank

    String bankAccountNo = '0912345678';

    String bankAccountName = 'NGUYEN VAN A';



    if (authState is Authenticated) {

      bankBin = authState.user.bankBin;

      bankAccountNo = authState.user.bankAccountNo;

      bankAccountName = authState.user.bankAccountName;

    }



    final pendingDebts = person.pendingDebts;

    final codes = pendingDebts.map((d) => d.debtCode).take(3).join(' ');

    final memo = '$codes TRANO';



    final qrPayload = VietQrEncoder.encode(

      bankBin: bankBin,

      accountNo: bankAccountNo,

      amount: person.totalPendingAmount,

      memo: memo,

    );



    showModalBottomSheet(

      context: context,

      isScrollControlled: true,

      backgroundColor: AppColors.surface,

      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),

      builder: (ctx) => SafeArea(

        child: Padding(

          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),

          child: Column(

            mainAxisSize: MainAxisSize.min,

            children: [

              Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),

              const SizedBox(height: 16),

              Text(

                'Mã VietQR nhận tiền từ ${person.debtorName}',

                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),

              ),

              const SizedBox(height: 4),

              Text(

                'Gộp ${pendingDebts.length} khoản nợ • Tổng: ${_currencyFormat.format(person.totalPendingAmount)} đ',

                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),

              ),

              const SizedBox(height: 18),

              Container(

                padding: const EdgeInsets.all(14),

                decoration: BoxDecoration(

                  color: Colors.white,

                  borderRadius: BorderRadius.circular(16),

                  border: Border.all(color: AppColors.primaryLight, width: 1.5),

                ),

                child: QrImageView(

                  data: qrPayload,

                  version: QrVersions.auto,

                  size: 210,

                  backgroundColor: Colors.white,

                  eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppColors.primaryDark),

                  dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppColors.textPrimary),

                ),

              ),

              const SizedBox(height: 14),

              Container(

                padding: const EdgeInsets.all(12),

                decoration: BoxDecoration(

                  color: AppColors.primarySoft.withValues(alpha: 0.5),

                  borderRadius: BorderRadius.circular(12),

                ),

                child: Column(

                  children: [

                    _buildCopyTile('STK nhận:', bankAccountNo),

                    const SizedBox(height: 6),

                    _buildCopyTile('Chủ tài khoản:', bankAccountName),

                    const SizedBox(height: 6),

                    _buildCopyTile('Nội dung:', memo),

                  ],

                ),

              ),

              const SizedBox(height: 16),

              ElevatedButton.icon(

                onPressed: () => Navigator.pop(ctx),

                icon: const Icon(Icons.check, color: Colors.white),

                label: const Text('Đóng'),

                style: ElevatedButton.styleFrom(

                  backgroundColor: AppColors.primary,

                  minimumSize: const Size.fromHeight(48),

                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),

                ),

              ),

            ],

          ),

        ),

      ),

    );

  }



  // --- THAO TÁC 4: QUÉT VIETQR ĐỂ TRẢ NỢ CHO CHỦ NỢ (KHI MÌNH LÀ NGƯỜI NỢ) ---

  void _showPayToCreditorQrDialog(PersonDebtSummaryModel person, {DebtDetailModel? singleDebt}) {

    final double amount = singleDebt != null ? singleDebt.amount : person.totalPendingAmount;

    final String memo = singleDebt != null

        ? '${singleDebt.debtCode} TRANO'

        : '${person.pendingDebts.map((d) => d.debtCode).take(3).join(' ')} TRANO';



    final String bankBin = (person.bankBin?.isNotEmpty == true) ? person.bankBin! : '970422';

    final String bankAccountNo = (person.bankAccountNo?.isNotEmpty == true)

        ? person.bankAccountNo!

        : (person.phoneNumber ?? '0912345678');

    final String bankAccountName = (person.bankAccountName?.isNotEmpty == true)

        ? person.bankAccountName!

        : person.debtorName.toUpperCase();



    final qrPayload = VietQrEncoder.encode(

      bankBin: bankBin,

      accountNo: bankAccountNo,

      amount: amount,

      memo: memo,

    );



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

                    const Icon(Icons.payment_rounded, color: Color(0xFFDC2626), size: 22),

                    const SizedBox(width: 8),

                    Flexible(

                      child: Text(

                        singleDebt != null

                            ? 'Trả nợ: ${singleDebt.expenseTitle}'

                            : 'Trả nợ gộp cho ${person.debtorName}',

                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),

                        textAlign: TextAlign.center,

                      ),

                    ),

                  ],

                ),

                const SizedBox(height: 4),

                Text(

                  'Số tiền cần chuyển: ${_currencyFormat.format(amount)} đ',

                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFFDC2626)),

                ),

                const SizedBox(height: 16),

                // Khung mã VietQR

                Container(

                  padding: const EdgeInsets.all(14),

                  decoration: BoxDecoration(

                    color: Colors.white,

                    borderRadius: BorderRadius.circular(16),

                    border: Border.all(color: const Color(0xFFFCA5A5), width: 1.5),

                    boxShadow: [

                      BoxShadow(

                        color: Colors.black.withValues(alpha: 0.05),

                        blurRadius: 8,

                        offset: const Offset(0, 3),

                      ),

                    ],

                  ),

                  child: QrImageView(

                    data: qrPayload,

                    version: QrVersions.auto,

                    size: 210,

                    backgroundColor: Colors.white,

                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF991B1B)),

                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppColors.textPrimary),

                  ),

                ),

                const SizedBox(height: 14),

                // Bảng chi tiết thông tin chuyển khoản kèm nút sao chép

                Container(

                  padding: const EdgeInsets.all(12),

                  decoration: BoxDecoration(

                    color: const Color(0xFFFEF2F2),

                    borderRadius: BorderRadius.circular(12),

                    border: Border.all(color: const Color(0xFFFECACA)),

                  ),

                  child: Column(

                    children: [

                      _buildCopyTile('Ngân hàng thụ hưởng:', 'MBBank (Mã BIN: $bankBin)'),

                      const SizedBox(height: 6),

                      _buildCopyTile('Số tài khoản nhận:', bankAccountNo),

                      const SizedBox(height: 6),

                      _buildCopyTile('Tên người nhận:', bankAccountName),

                      const SizedBox(height: 6),

                      _buildCopyTile('Số tiền:', '${_currencyFormat.format(amount)} đ'),

                      const SizedBox(height: 6),

                      _buildCopyTile('Nội dung chuyển khoản:', memo),

                    ],

                  ),

                ),

                const SizedBox(height: 12),

                Container(

                  padding: const EdgeInsets.all(10),

                  decoration: BoxDecoration(

                    color: Colors.amber.withValues(alpha: 0.12),

                    borderRadius: BorderRadius.circular(10),

                    border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),

                  ),

                  child: const Row(

                    children: [

                      Icon(Icons.info_outline_rounded, color: Colors.orange, size: 18),

                      SizedBox(width: 8),

                      Expanded(

                        child: Text(

                          'Mở app ngân hàng quét mã QR trên hoặc sao chép thông tin. Giữ đúng nội dung để hệ thống tự động gạch nợ!',

                          style: TextStyle(fontSize: 11.5, color: Colors.brown, height: 1.3),

                        ),

                      ),

                    ],

                  ),

                ),

                const SizedBox(height: 16),

                Row(

                  children: [

                    Expanded(

                      child: OutlinedButton.icon(

                        onPressed: () {

                          final copyText = 'STK: $bankAccountNo ($bankAccountName) - Ngân hàng BIN: $bankBin\nSố tiền: ${_currencyFormat.format(amount)} đ\nNội dung: $memo';

                          Clipboard.setData(ClipboardData(text: copyText));

                          ScaffoldMessenger.of(context).showSnackBar(

                            const SnackBar(

                              content: Text('Đã sao chép toàn bộ thông tin thanh toán!'),

                              backgroundColor: AppColors.primary,

                            ),

                          );

                        },

                        icon: const Icon(Icons.copy_all_rounded, size: 16),

                        label: const Text('Chép thông tin'),

                        style: OutlinedButton.styleFrom(

                          minimumSize: const Size.fromHeight(46),

                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),

                        ),

                      ),

                    ),

                    const SizedBox(width: 10),

                    Expanded(

                      child: ElevatedButton(

                        onPressed: () => Navigator.pop(ctx),

                        style: ElevatedButton.styleFrom(

                          backgroundColor: const Color(0xFFDC2626),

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



  // --- THAO TÁC 5: NHẮC NỢ GỘP VÀ CHIA SẺ NỘI DUNG TỔNG HỢP ---

  void _onShareReminder(PersonDebtSummaryModel person) {

    final authState = context.read<AuthBloc>().state;

    String bankAccountNo = '';

    String bankAccountName = '';



    if (authState is Authenticated) {

      bankAccountNo = authState.user.bankAccountNo;

      bankAccountName = authState.user.bankAccountName;

    }



    final buffer = StringBuffer();

    buffer.writeln('Chào ${person.debtorName}, bạn hiện có ${person.pendingDebts.length} khoản nợ cần thanh toán:');



    for (int i = 0; i < person.pendingDebts.length; i++) {

      final d = person.pendingDebts[i];

      buffer.writeln('${i + 1}. ${d.expenseTitle}: ${_currencyFormat.format(d.amount)} đ (Mã: ${d.debtCode})');

    }



    buffer.writeln('👉 TỔNG NỢ CỘNG DỒN: ${_currencyFormat.format(person.totalPendingAmount)} đ');

    if (bankAccountNo.isNotEmpty) {

      buffer.writeln('Thông tin nhận: STK $bankAccountNo ($bankAccountName)');

    }

    buffer.writeln('Nhờ bạn chuyển khoản giúp mình nhé! Cảm ơn bạn.');



    final message = buffer.toString();



    showDialog(

      context: context,

      builder: (ctx) => AlertDialog(

        backgroundColor: AppColors.surface,

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),

        title: Row(

          children: [

            Container(

              padding: const EdgeInsets.all(8),

              decoration: BoxDecoration(

                color: AppColors.primarySoft,

                borderRadius: BorderRadius.circular(10),

              ),

              child: const Icon(Icons.notifications_active_rounded, color: AppColors.primary, size: 20),

            ),

            const SizedBox(width: 10),

            Expanded(

              child: Text(

                'Nhắc nợ: ${person.debtorName}',

                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),

                overflow: TextOverflow.ellipsis,

              ),

            ),

          ],

        ),

        content: SingleChildScrollView(

          child: Column(

            mainAxisSize: MainAxisSize.min,

            crossAxisAlignment: CrossAxisAlignment.stretch,

            children: [

              Container(

                padding: const EdgeInsets.all(12),

                decoration: BoxDecoration(

                  color: AppColors.background,

                  borderRadius: BorderRadius.circular(12),

                  border: Border.all(color: AppColors.border),

                ),

                child: SelectableText(message, style: const TextStyle(fontSize: 13, height: 1.4)),

              ),

              const SizedBox(height: 14),

              // Nút 1: Bắn thông báo đẩy thẳng lên máy bạn bè

              ElevatedButton.icon(

                onPressed: () async {

                  if (person.isAppUser && person.debtorId != null) {

                    Navigator.pop(ctx);

                    ScaffoldMessenger.of(context).showSnackBar(

                      const SnackBar(

                        content: Text('Đang gửi thông báo đẩy đến điện thoại...'),

                        backgroundColor: AppColors.primary,

                        duration: Duration(seconds: 1),

                      ),

                    );

                    final res = await _debtRepository.sendDebtReminder(person.debtorId!);

                    if (!mounted) return;

                    ScaffoldMessenger.of(context).showSnackBar(

                      SnackBar(

                        content: Text(res.message),

                        backgroundColor: res.success ? AppColors.success : AppColors.error,

                      ),

                    );

                  } else {

                    ScaffoldMessenger.of(context).showSnackBar(

                      const SnackBar(

                        content: Text('Người nợ này là khách ngoài (chưa cài app). Bạn hãy dùng nút gửi qua Zalo/Messenger bên dưới nhé!'),

                        backgroundColor: AppColors.warning,

                      ),

                    );

                  }

                },

                icon: const Icon(Icons.send_to_mobile_rounded, size: 18, color: Colors.white),

                label: Text(

                  person.isAppUser ? 'Bắn thông báo qua App' : 'Bắn thông báo (Cần app)',

                  style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white),

                ),

                style: ElevatedButton.styleFrom(

                  backgroundColor: person.isAppUser ? AppColors.primary : Colors.grey,

                  padding: const EdgeInsets.symmetric(vertical: 12),

                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),

                ),

              ),

              const SizedBox(height: 8),

              // Nút 2: Gửi qua Zalo / Messenger / SMS

              OutlinedButton.icon(

                onPressed: () {

                  Navigator.pop(ctx);

                  Share.share(message, subject: 'Nhắc nợ: ${person.debtorName}');

                },

                icon: const Icon(Icons.share_rounded, size: 18, color: AppColors.primaryDark),

                label: const Text(

                  'Chia sẻ qua Zalo / SMS',

                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryDark),

                ),

                style: OutlinedButton.styleFrom(

                  padding: const EdgeInsets.symmetric(vertical: 12),

                  side: const BorderSide(color: AppColors.primary),

                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),

                ),

              ),

            ],

          ),

        ),

        actions: [

          TextButton(

            onPressed: () {

              Clipboard.setData(ClipboardData(text: message));

              Navigator.pop(ctx);

              ScaffoldMessenger.of(context).showSnackBar(

                const SnackBar(

                  content: Text('Đã sao chép nội dung nhắc nợ vào bộ nhớ tạm'),

                  backgroundColor: AppColors.primary,

                ),

              );

            },

            child: const Text('Sao chép tin nhắn'),

          ),

          TextButton(

            onPressed: () => Navigator.pop(ctx),

            child: const Text('Đóng', style: TextStyle(color: AppColors.textSecondary)),

          ),

        ],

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
                SnackBar(content: Text('Đã chép: '), duration: const Duration(seconds: 1)),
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
                const Icon(Icons.copy_rounded, size: 14, color: AppColors.primary),
              ],
            ),
          ),
        ),
      ],
    );
  }



  @override

  Widget build(BuildContext context) {

    return Scaffold(

      backgroundColor: AppColors.background,

      appBar: AppBar(

        title: Text(_asCreditor ? 'Sổ nợ cần thu' : 'Sổ nợ cần trả'),

        actions: [

          IconButton(

            icon: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF6366F1)),

            tooltip: 'Tinh giản nợ chéo',

            onPressed: () => context.push('/debt-simplification'),

          ),

          IconButton(

            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),

            tooltip: 'Làm mới dữ liệu',

            onPressed: _loadAggregatedDebts,

          ),

          IconButton(

            icon: const Icon(Icons.home_rounded, color: AppColors.primary),

            tooltip: 'Về trang chủ',

            onPressed: () => context.go('/home', extra: {'refresh': true}),

          ),

        ],

      ),

      body: SafeArea(

        child: RefreshIndicator(

          onRefresh: _loadAggregatedDebts,

          color: AppColors.primary,

          child: Column(

            children: [

              // 1. THANH CHUYỂN ĐỔI TAB: "CẦN THU" (Họ nợ tôi) vs "CẦN TRẢ" (Tôi nợ họ)

              _buildDirectionToggle(),



              // 1.5. NÚT TINH GIẢN NỢ CHÉO (MIN-CASH-FLOW)

              Container(

                margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),

                decoration: BoxDecoration(

                  gradient: const LinearGradient(

                    colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],

                    begin: Alignment.centerLeft,

                    end: Alignment.centerRight,

                  ),

                  borderRadius: BorderRadius.circular(14),

                  boxShadow: [

                    BoxShadow(

                      color: const Color(0xFF6366F1).withValues(alpha: 0.28),

                      blurRadius: 8,

                      offset: const Offset(0, 3),

                    ),

                  ],

                ),

                child: Material(

                  color: Colors.transparent,

                  child: InkWell(

                    onTap: () => context.push('/debt-simplification'),

                    borderRadius: BorderRadius.circular(14),

                    child: Padding(

                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),

                      child: Row(

                        children: [

                          Container(

                            padding: const EdgeInsets.all(6),

                            decoration: BoxDecoration(

                              color: Colors.white.withValues(alpha: 0.2),

                              shape: BoxShape.circle,

                            ),

                            child: const Icon(Icons.auto_awesome_rounded, color: Colors.amberAccent, size: 16),

                          ),

                          const SizedBox(width: 10),

                          const Expanded(

                            child: Column(

                              crossAxisAlignment: CrossAxisAlignment.start,

                              children: [

                                Row(

                                  children: [

                                    Text(

                                      'Tinh giản nợ chéo (Min-Cash-Flow)',

                                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),

                                    ),

                                    SizedBox(width: 6),

                                    Text(

                                      '⚡ Tối ưu',

                                      style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.w800, fontSize: 10),

                                    ),

                                  ],

                                ),

                                SizedBox(height: 2),

                                Text(

                                  'Cấn trừ nợ đa bên giúp giảm 50-70% số lần chuyển tiền',

                                  style: TextStyle(color: Colors.white70, fontSize: 11),

                                ),

                              ],

                            ),

                          ),

                          const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white70, size: 12),

                        ],

                      ),

                    ),

                  ),

                ),

              ),



              // 2. HEADER HERO: Tổng nợ cộng dồn

              _buildHeroSummaryBanner(),



              // 3. TÌM KIẾM & BỘ LỌC

              Padding(

                padding: const EdgeInsets.symmetric(horizontal: 20),

                child: Column(

                  children: [

                    TextField(

                      controller: _searchController,

                      decoration: InputDecoration(

                        hintText: _asCreditor

                            ? 'Tìm người nợ theo tên hoặc SĐT...'

                            : 'Tìm chủ nợ theo tên hoặc SĐT...',

                        prefixIcon: const Icon(Icons.search_rounded, color: AppColors.primary),

                        suffixIcon: _searchController.text.isNotEmpty

                            ? IconButton(

                                icon: const Icon(Icons.clear_rounded, size: 18),

                                onPressed: () {

                                  _searchController.clear();

                                  _applyFilter();

                                },

                              )

                            : null,

                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),

                      ),

                    ),

                    const SizedBox(height: 10),

                    Row(

                      children: [

                        _buildFilterChip('Tất cả', 'all'),

                        const SizedBox(width: 8),

                        _buildFilterChip(_asCreditor ? 'Còn nợ' : 'Chưa trả', 'pending'),

                        const SizedBox(width: 8),

                        _buildFilterChip('Đã trả xong', 'settled'),

                      ],

                    ),

                  ],

                ),

              ),

              const SizedBox(height: 10),



              // 4. DANH SÁCH NGƯỜI NỢ / CHỦ NỢ VỚI CÔNG NỢ CỘNG DỒN

              Expanded(

                child: _isLoading

                    ? const Center(child: CircularProgressIndicator(color: AppColors.primary))

                    : _errorMessage != null

                        ? _buildErrorView()

                        : _filteredPersons.isEmpty

                            ? _buildEmptyView()

                            : ListView.builder(

                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),

                                itemCount: _filteredPersons.length,

                                itemBuilder: (context, index) {

                                  final person = _filteredPersons[index];

                                  return _buildPersonCard(person);

                                },

                              ),

              ),

            ],

          ),

        ),

      ),

    );

  }



  // --- WIDGET CHUYỂN TAB CẦN THU / CẦN TRẢ ---

  Widget _buildDirectionToggle() {

    return Container(

      margin: const EdgeInsets.fromLTRB(20, 10, 20, 4),

      decoration: BoxDecoration(

        color: const Color(0xFFE2E8F0),

        borderRadius: BorderRadius.circular(14),

      ),

      padding: const EdgeInsets.all(4),

      child: Row(

        children: [

          // Tab 1: Cần thu

          Expanded(

            child: GestureDetector(

              onTap: () {

                if (!_asCreditor) {

                  setState(() {

                    _asCreditor = true;

                    _expandedPersonKeys.clear();

                  });

                  _loadAggregatedDebts();

                }

              },

              child: AnimatedContainer(

                duration: const Duration(milliseconds: 200),

                padding: const EdgeInsets.symmetric(vertical: 9),

                decoration: BoxDecoration(

                  color: _asCreditor ? Colors.white : Colors.transparent,

                  borderRadius: BorderRadius.circular(10),

                  boxShadow: _asCreditor

                      ? [

                          BoxShadow(

                            color: Colors.black.withValues(alpha: 0.08),

                            blurRadius: 4,

                            offset: const Offset(0, 2),

                          ),

                        ]

                      : null,

                ),

                child: Row(

                  mainAxisAlignment: MainAxisAlignment.center,

                  children: [

                    Icon(

                      Icons.arrow_downward_rounded,

                      size: 16,

                      color: _asCreditor ? AppColors.primary : AppColors.textSecondary,

                    ),

                    const SizedBox(width: 6),

                    Text(

                      'Cần thu (Họ nợ tôi)',

                      style: TextStyle(

                        fontSize: 13,

                        fontWeight: _asCreditor ? FontWeight.w700 : FontWeight.w500,

                        color: _asCreditor ? AppColors.primaryDark : AppColors.textSecondary,

                      ),

                    ),

                  ],

                ),

              ),

            ),

          ),

          // Tab 2: Cần trả

          Expanded(

            child: GestureDetector(

              onTap: () {

                if (_asCreditor) {

                  setState(() {

                    _asCreditor = false;

                    _expandedPersonKeys.clear();

                  });

                  _loadAggregatedDebts();

                }

              },

              child: AnimatedContainer(

                duration: const Duration(milliseconds: 200),

                padding: const EdgeInsets.symmetric(vertical: 9),

                decoration: BoxDecoration(

                  color: !_asCreditor ? Colors.white : Colors.transparent,

                  borderRadius: BorderRadius.circular(10),

                  boxShadow: !_asCreditor

                      ? [

                          BoxShadow(

                            color: Colors.black.withValues(alpha: 0.08),

                            blurRadius: 4,

                            offset: const Offset(0, 2),

                          ),

                        ]

                      : null,

                ),

                child: Row(

                  mainAxisAlignment: MainAxisAlignment.center,

                  children: [

                    Icon(

                      Icons.arrow_upward_rounded,

                      size: 16,

                      color: !_asCreditor ? const Color(0xFFDC2626) : AppColors.textSecondary,

                    ),

                    const SizedBox(width: 6),

                    Text(

                      'Cần trả (Tôi nợ họ)',

                      style: TextStyle(

                        fontSize: 13,

                        fontWeight: !_asCreditor ? FontWeight.w700 : FontWeight.w500,

                        color: !_asCreditor ? const Color(0xFFDC2626) : AppColors.textSecondary,

                      ),

                    ),

                  ],

                ),

              ),

            ),

          ),

        ],

      ),

    );

  }



  // --- WIDGET HERO SUMMARY BANNER ---

  Widget _buildHeroSummaryBanner() {

    final isReceivable = _asCreditor;



    return Container(

      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),

      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(

        gradient: LinearGradient(

          colors: isReceivable

              ? [AppColors.primary, AppColors.primaryDark]

              : [const Color(0xFFE11D48), const Color(0xFFBE123C)],

          begin: Alignment.topLeft,

          end: Alignment.bottomRight,

        ),

        borderRadius: BorderRadius.circular(20),

        boxShadow: [

          BoxShadow(

            color: (isReceivable ? AppColors.primary : const Color(0xFFE11D48)).withValues(alpha: 0.28),

            blurRadius: 16,

            offset: const Offset(0, 6),

          ),

        ],

      ),

      child: Row(

        children: [

          Expanded(

            child: Column(

              crossAxisAlignment: CrossAxisAlignment.start,

              children: [

                Text(

                  isReceivable

                      ? 'TỔNG TIỀN CẦN THU (CỘNG DỒN)'

                      : 'TỔNG TIỀN BẠN CẦN TRẢ (CỘNG DỒN)',

                  style: const TextStyle(

                    color: Colors.white70,

                    fontSize: 11,

                    fontWeight: FontWeight.w700,

                    letterSpacing: 0.5,

                  ),

                ),

                const SizedBox(height: 6),

                Text(

                  _isLoading ? '...' : '${_currencyFormat.format(_totalPendingAll)} đ',

                  style: const TextStyle(

                    color: Colors.white,

                    fontSize: 24,

                    fontWeight: FontWeight.w800,

                    letterSpacing: -0.5,

                  ),

                ),

                const SizedBox(height: 4),

                Text(

                  isReceivable

                      ? '$_totalPendingDebtorsCount người hiện đang có khoản nợ chưa trả'

                      : 'Bạn đang có khoản nợ cần trả cho $_totalPendingDebtorsCount người',

                  style: const TextStyle(color: Colors.white70, fontSize: 12),

                ),

              ],

            ),

          ),

          Container(

            padding: const EdgeInsets.all(12),

            decoration: BoxDecoration(

              color: Colors.white.withValues(alpha: 0.18),

              shape: BoxShape.circle,

            ),

            child: Icon(

              isReceivable ? Icons.calculate_rounded : Icons.payments_rounded,

              color: Colors.white,

              size: 28,

            ),

          ),

        ],

      ),

    );

  }



  Widget _buildFilterChip(String label, String filterKey) {

    final isSelected = _selectedFilter == filterKey;

    return ChoiceChip(

      label: Text(

        label,

        style: TextStyle(

          fontSize: 12,

          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,

          color: isSelected ? Colors.white : AppColors.textSecondary,

        ),

      ),

      selected: isSelected,

      selectedColor: _asCreditor ? AppColors.primary : const Color(0xFFDC2626),

      backgroundColor: AppColors.surface,

      side: BorderSide(

        color: isSelected

            ? (_asCreditor ? AppColors.primary : const Color(0xFFDC2626))

            : AppColors.border,

      ),

      onSelected: (val) {

        if (val) {

          setState(() {

            _selectedFilter = filterKey;

          });

          _applyFilter();

        }

      },

    );

  }



  Widget _buildErrorView() {

    return Center(

      child: Column(

        mainAxisSize: MainAxisSize.min,

        children: [

          Text(_errorMessage!, style: const TextStyle(color: AppColors.textSecondary)),

          const SizedBox(height: 12),

          ElevatedButton(onPressed: _loadAggregatedDebts, child: const Text('Thử lại')),

        ],

      ),

    );

  }



  Widget _buildEmptyView() {

    return Center(

      child: Padding(

        padding: const EdgeInsets.all(32),

        child: Column(

          mainAxisSize: MainAxisSize.min,

          children: [

            Icon(

              _asCreditor ? Icons.assignment_outlined : Icons.check_circle_outline_rounded,

              size: 54,

              color: (_asCreditor ? AppColors.textSecondary : AppColors.success).withValues(alpha: 0.6),

            ),

            const SizedBox(height: 12),

            Text(

              _asCreditor ? 'Chưa tìm thấy người nợ nào' : 'Bạn không nợ ai cả! 🎉',

              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),

            ),

            const SizedBox(height: 4),

            Text(

              _asCreditor

                  ? 'Các khoản nợ tạo ra từ việc chia bill sẽ tự động được gom nhóm và cộng dồn theo từng người tại đây.'

                  : 'Tất cả các khoản chi tiêu đã được bạn thanh toán sòng phẳng. Khi có bill mới cần bạn góp tiền, nó sẽ xuất hiện ở đây.',

              textAlign: TextAlign.center,

              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),

            ),

          ],

        ),

      ),

    );

  }



  // --- CARD ĐẠI DIỆN CHO 1 NGƯỜI (CỘNG DỒN + LỊCH SỬ NỢ) ---

  Widget _buildPersonCard(PersonDebtSummaryModel person) {

    final key = _getPersonKey(person);

    final isExpanded = _expandedPersonKeys.contains(key);

    final hasPending = person.hasPendingDebts;

    final isReceivable = _asCreditor;



    return Container(

      margin: const EdgeInsets.only(bottom: 14),

      decoration: BoxDecoration(

        color: AppColors.surface,

        borderRadius: BorderRadius.circular(18),

        border: Border.all(

          color: hasPending

              ? (isReceivable ? AppColors.primaryLight : const Color(0xFFFECACA))

              : AppColors.border,

          width: hasPending ? 1.5 : 1.0,

        ),

        boxShadow: [

          BoxShadow(

            color: hasPending

                ? (isReceivable ? AppColors.primarySoft : const Color(0xFFFEE2E2)).withValues(alpha: 0.4)

                : Colors.black.withValues(alpha: 0.03),

            blurRadius: 12,

            offset: const Offset(0, 4),

          ),

        ],

      ),

      child: Column(

        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [

          // 1. HEADER CARD: Thông tin người nợ/chủ nợ & TỔNG TIỀN CỘNG DỒN

          InkWell(

            onTap: () => _toggleExpand(key),

            borderRadius: BorderRadius.circular(18),

            child: Padding(

              padding: const EdgeInsets.all(16),

              child: Row(

                children: [

                  CircleAvatar(

                    radius: 24,

                    backgroundColor: hasPending

                        ? (isReceivable ? AppColors.primarySoft : const Color(0xFFFEE2E2))

                        : const Color(0xFFF1F5F9),

                    child: Text(

                      person.debtorName.isNotEmpty ? person.debtorName.substring(0, 1).toUpperCase() : '?',

                      style: TextStyle(

                        fontSize: 16,

                        fontWeight: FontWeight.w700,

                        color: hasPending

                            ? (isReceivable ? AppColors.primaryDark : const Color(0xFFDC2626))

                            : AppColors.textSecondary,

                      ),

                    ),

                  ),

                  const SizedBox(width: 14),

                  Expanded(

                    child: Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        Row(

                          children: [

                            Flexible(

                              child: Text(

                                person.debtorName,

                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),

                                overflow: TextOverflow.ellipsis,

                              ),

                            ),

                            const SizedBox(width: 6),

                            Container(

                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),

                              decoration: BoxDecoration(

                                color: isReceivable

                                    ? (person.isAppUser ? AppColors.primarySoft : const Color(0xFFF1F5F9))

                                    : const Color(0xFFFEF2F2),

                                borderRadius: BorderRadius.circular(6),

                              ),

                              child: Text(

                                isReceivable

                                    ? (person.isAppUser ? 'Thành viên' : 'Khách ngoài')

                                    : 'Chủ nợ',

                                style: TextStyle(

                                  fontSize: 10,

                                  fontWeight: FontWeight.w600,

                                  color: isReceivable

                                      ? (person.isAppUser ? AppColors.primaryDark : AppColors.textSecondary)

                                      : const Color(0xFFDC2626),

                                ),

                              ),

                            ),

                          ],

                        ),

                        const SizedBox(height: 3),

                        Text(

                          isReceivable

                              ? (hasPending

                                  ? 'Đang nợ ${person.pendingCount} khoản bill'

                                  : 'Đã thanh toán sòng phẳng (${person.paidCount} bill)')

                              : (hasPending

                                  ? 'Bạn đang nợ ${person.pendingCount} khoản bill'

                                  : 'Bạn đã trả hết (${person.paidCount} bill)'),

                          style: TextStyle(

                            fontSize: 12,

                            color: hasPending

                                ? (isReceivable ? AppColors.warning : const Color(0xFFDC2626))

                                : AppColors.success,

                            fontWeight: FontWeight.w500,

                          ),

                        ),

                      ],

                    ),

                  ),

                  // TỔNG TIỀN CỘNG DỒN

                  Column(

                    crossAxisAlignment: CrossAxisAlignment.end,

                    children: [

                      Text(

                        hasPending

                            ? (isReceivable

                                ? '${_currencyFormat.format(person.totalPendingAmount)} đ'

                                : '-${_currencyFormat.format(person.totalPendingAmount)} đ')

                            : '0 đ',

                        style: TextStyle(

                          fontSize: 17,

                          fontWeight: FontWeight.w800,

                          color: hasPending

                              ? (isReceivable ? AppColors.error : const Color(0xFFDC2626))

                              : AppColors.success,

                        ),

                      ),

                      const SizedBox(height: 2),

                      Row(

                        children: [

                          Text(

                            isExpanded ? 'Thu gọn' : 'Xem ${person.debts.length} bill',

                            style: TextStyle(

                              fontSize: 11,

                              color: isReceivable ? AppColors.primary : const Color(0xFFDC2626),

                              fontWeight: FontWeight.w600,

                            ),

                          ),

                          Icon(

                            isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,

                            size: 16,

                            color: isReceivable ? AppColors.primary : const Color(0xFFDC2626),

                          ),

                        ],

                      ),

                    ],

                  ),

                ],

              ),

            ),

          ),



          // 2. THANH CÔNG CỤ NHANH KHI ĐANG CÒN NỢ

          if (hasPending)

            Container(

              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),

              decoration: BoxDecoration(

                color: (isReceivable ? AppColors.primarySoft : const Color(0xFFFEF2F2)).withValues(alpha: 0.35),

                border: const Border(

                  top: BorderSide(color: AppColors.border),

                  bottom: BorderSide(color: AppColors.border),

                ),

              ),

              child: isReceivable

                  // --- CÔNG CỤ KHI MÌNH LÀ CHỦ NỢ (CẦN THU) ---

                  ? Row(

                      children: [

                        // Nút 1: Tạo VietQR gộp nhận tiền

                        Expanded(

                          child: OutlinedButton.icon(

                            onPressed: () => _showAggregatedQrDialog(person),

                            icon: const Icon(Icons.qr_code_rounded, size: 16, color: AppColors.primary),

                            label: const Text('QR gộp', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),

                            style: OutlinedButton.styleFrom(

                              padding: const EdgeInsets.symmetric(vertical: 8),

                              side: const BorderSide(color: AppColors.primary),

                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),

                              backgroundColor: Colors.white,

                            ),

                          ),

                        ),

                        const SizedBox(width: 8),

                        // Nút 2: Nhắc nợ gộp

                        Expanded(

                          child: OutlinedButton.icon(

                            onPressed: () => _onShareReminder(person),

                            icon: const Icon(Icons.share_outlined, size: 16, color: AppColors.primaryDark),

                            label: const Text('Nhắc nợ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),

                            style: OutlinedButton.styleFrom(

                              padding: const EdgeInsets.symmetric(vertical: 8),

                              side: const BorderSide(color: AppColors.primaryDark),

                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),

                              backgroundColor: Colors.white,

                            ),

                          ),

                        ),

                        const SizedBox(width: 8),

                        // Nút 3: Gạch nợ toàn bộ

                        Expanded(

                          child: ElevatedButton.icon(

                            onPressed: () => _onSettleAllDebtsForPerson(person),

                            icon: const Icon(Icons.check_circle_outline, size: 16, color: Colors.white),

                            label: const Text('Đã trả hết', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),

                            style: ElevatedButton.styleFrom(

                              padding: const EdgeInsets.symmetric(vertical: 8),

                              backgroundColor: AppColors.success,

                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),

                            ),

                          ),

                        ),

                      ],

                    )

                  // --- CÔNG CỤ KHI MÌNH LÀ NGƯỜI NỢ (CẦN TRẢ) ---

                  : Row(

                      children: [

                        // Nút 1: Quét VietQR chuyển khoản trả nợ gộp

                        Expanded(

                          child: ElevatedButton.icon(

                            onPressed: () => _showPayToCreditorQrDialog(person),

                            icon: const Icon(Icons.qr_code_scanner_rounded, size: 16, color: Colors.white),

                            label: const Text('Quét VietQR trả nợ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),

                            style: ElevatedButton.styleFrom(

                              padding: const EdgeInsets.symmetric(vertical: 8),

                              backgroundColor: const Color(0xFFDC2626),

                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),

                            ),

                          ),

                        ),

                        const SizedBox(width: 8),

                        // Nút 2: Xem & chép nhanh STK

                        OutlinedButton.icon(

                          onPressed: () {

                            final stk = person.bankAccountNo ?? person.phoneNumber ?? '';

                            if (stk.isNotEmpty) {

                              Clipboard.setData(ClipboardData(text: stk));

                              ScaffoldMessenger.of(context).showSnackBar(

                                SnackBar(

                                  content: Text('Đã chép STK của ${person.debtorName}: $stk'),

                                  backgroundColor: AppColors.primary,

                                ),

                              );

                            } else {

                              _showPayToCreditorQrDialog(person);

                            }

                          },

                          icon: const Icon(Icons.copy_rounded, size: 15, color: Color(0xFFDC2626)),

                          label: const Text('Chép STK', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),

                          style: OutlinedButton.styleFrom(

                            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),

                            side: const BorderSide(color: Color(0xFFDC2626)),

                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),

                            backgroundColor: Colors.white,

                          ),

                        ),

                      ],

                    ),

            ),



          // 3. CHI TIẾT LỊCH SỬ NỢ CỦA NGƯỜI NÀY (Expandable History)

          if (isExpanded)

            Padding(

              padding: const EdgeInsets.all(16),

              child: Column(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Row(

                    mainAxisAlignment: MainAxisAlignment.spaceBetween,

                    children: [

                      const Text(

                        'Lịch sử chi tiết các bill:',

                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),

                      ),

                      Text(

                        '${person.debts.length} giao dịch',

                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),

                      ),

                    ],

                  ),

                  const SizedBox(height: 10),

                  ...person.debts.map((debt) => _buildDebtItemRow(debt, person)),

                ],

              ),

            ),

        ],

      ),

    );

  }



  // --- MỖI BILL LẺ TRONG LỊCH SỬ CỦA 1 NGƯỜI ---

  Widget _buildDebtItemRow(DebtDetailModel debt, PersonDebtSummaryModel person) {

    final isPaid = debt.status.toLowerCase() == 'paid';

    final dateStr = debt.createdAt != null ? _dateFormat.format(debt.createdAt!.toLocal()) : '';

    final isReceivable = _asCreditor;



    return Container(

      margin: const EdgeInsets.only(bottom: 8),

      padding: const EdgeInsets.all(12),

      decoration: BoxDecoration(

        color: isPaid ? const Color(0xFFF8FAFC) : AppColors.surface,

        borderRadius: BorderRadius.circular(12),

        border: Border.all(

          color: isPaid

              ? AppColors.border

              : (isReceivable ? AppColors.primaryLight : const Color(0xFFFECACA)),

        ),

      ),

      child: Row(

        children: [

          // Icon trạng thái bill

          Container(

            width: 34,

            height: 34,

            decoration: BoxDecoration(

              color: isPaid

                  ? AppColors.success.withValues(alpha: 0.12)

                  : (isReceivable ? AppColors.primarySoft : const Color(0xFFFEE2E2)),

              shape: BoxShape.circle,

            ),

            child: Icon(

              isPaid

                  ? Icons.check_circle_rounded

                  : (isReceivable ? Icons.pending_actions_rounded : Icons.north_east_rounded),

              size: 18,

              color: isPaid

                  ? AppColors.success

                  : (isReceivable ? AppColors.primary : const Color(0xFFDC2626)),

            ),

          ),

          const SizedBox(width: 12),

          // Tiêu đề & thời gian & mã bill

          Expanded(

            child: Column(

              crossAxisAlignment: CrossAxisAlignment.start,

              children: [

                Text(

                  debt.expenseTitle,

                  style: TextStyle(

                    fontSize: 13,

                    fontWeight: FontWeight.w700,

                    decoration: isPaid ? TextDecoration.lineThrough : null,

                    color: isPaid ? AppColors.textSecondary : AppColors.textPrimary,

                  ),

                ),

                const SizedBox(height: 2),

                Text(

                  'Mã: ${debt.debtCode} ${dateStr.isNotEmpty ? "• $dateStr" : ""}',

                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),

                ),

              ],

            ),

          ),

          // Số tiền & nút thao tác

          Column(

            crossAxisAlignment: CrossAxisAlignment.end,

            children: [

              Text(

                '${_currencyFormat.format(debt.amount)} đ',

                style: TextStyle(

                  fontSize: 13,

                  fontWeight: FontWeight.w800,

                  color: isPaid ? AppColors.success : (isReceivable ? AppColors.error : const Color(0xFFDC2626)),

                ),

              ),

              const SizedBox(height: 4),

              if (!isPaid)

                isReceivable

                    // --- THAO TÁC CỦA CHỦ NỢ (CẦN THU) ---

                    ? Row(

                        mainAxisSize: MainAxisSize.min,

                        children: [

                          // Xem QR lẻ của bill này

                          InkWell(

                            onTap: () {

                              context.push(

                                '/qr-payment',

                                extra: {

                                  'debtId': debt.id,

                                  'debtorName': debt.debtorName,

                                  'amount': debt.amount,

                                  'debtCode': debt.debtCode,

                                  'title': debt.expenseTitle,

                                },

                              );

                            },

                            child: Container(

                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),

                              decoration: BoxDecoration(

                                color: AppColors.primarySoft,

                                borderRadius: BorderRadius.circular(6),

                              ),

                              child: const Text('QR lẻ', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.primaryDark)),

                            ),

                          ),

                          const SizedBox(width: 6),

                          // Gạch nợ bill này

                          InkWell(

                            onTap: () => _onSettleSingleDebt(debt),

                            child: Container(

                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),

                              decoration: BoxDecoration(

                                color: AppColors.success.withValues(alpha: 0.15),

                                borderRadius: BorderRadius.circular(6),

                              ),

                              child: const Text('Gạch nợ', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.success)),

                            ),

                          ),

                        ],

                      )

                    // --- THAO TÁC CỦA NGƯỜI NỢ (CẦN TRẢ) ---

                    : Row(

                        mainAxisSize: MainAxisSize.min,

                        children: [

                          // Quét VietQR trả nợ riêng cho bill lẻ này

                          InkWell(

                            onTap: () => _showPayToCreditorQrDialog(person, singleDebt: debt),

                            child: Container(

                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),

                              decoration: BoxDecoration(

                                color: const Color(0xFFFEE2E2),

                                borderRadius: BorderRadius.circular(6),

                                border: Border.all(color: const Color(0xFFFCA5A5)),

                              ),

                              child: const Row(

                                mainAxisSize: MainAxisSize.min,

                                children: [

                                  Icon(Icons.qr_code_rounded, size: 12, color: Color(0xFFDC2626)),

                                  SizedBox(width: 4),

                                  Text(

                                    'Trả nợ',

                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),

                                  ),

                                ],

                              ),

                            ),

                          ),

                        ],

                      )

              else

                Container(

                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),

                  decoration: BoxDecoration(

                    color: AppColors.success.withValues(alpha: 0.12),

                    borderRadius: BorderRadius.circular(4),

                  ),

                  child: const Text('Đã trả', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.success)),

                ),

            ],

          ),

        ],

      ),

    );

  }

}

