/// Model đại diện cho 1 giao dịch nợ sau khi đã được tinh giản (tối ưu hóa)
class SimplifiedTransactionModel {
  final String fromUserId;
  final String fromUserName;
  final String? fromUserPhone;
  final String toUserId;
  final String toUserName;
  final String? toUserPhone;
  final double amount;
  final String? bankBin;
  final String? bankAccountNo;
  final String? bankAccountName;

  SimplifiedTransactionModel({
    required this.fromUserId,
    required this.fromUserName,
    this.fromUserPhone,
    required this.toUserId,
    required this.toUserName,
    this.toUserPhone,
    required this.amount,
    this.bankBin,
    this.bankAccountNo,
    this.bankAccountName,
  });

  factory SimplifiedTransactionModel.fromJson(Map<String, dynamic> json) {
    return SimplifiedTransactionModel(
      fromUserId: json['fromUserId'] as String? ?? '',
      fromUserName: json['fromUserName'] as String? ?? 'Khách ngoài',
      fromUserPhone: json['fromUserPhone'] as String?,
      toUserId: json['toUserId'] as String? ?? '',
      toUserName: json['toUserName'] as String? ?? 'Người nhận',
      toUserPhone: json['toUserPhone'] as String?,
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      bankBin: json['bankBin'] as String?,
      bankAccountNo: json['bankAccountNo'] as String?,
      bankAccountName: json['bankAccountName'] as String?,
    );
  }
}

/// Model tổng kết kết quả Tinh giản nợ chéo (Min-Cash-Flow)
class DebtSimplificationResultModel {
  final int originalTransactionsCount;
  final double originalTotalAmount;
  final int simplifiedTransactionsCount;
  final double simplifiedTotalAmount;
  final int savedTransactionsCount;
  final List<SimplifiedTransactionModel> transactions;

  DebtSimplificationResultModel({
    required this.originalTransactionsCount,
    required this.originalTotalAmount,
    required this.simplifiedTransactionsCount,
    required this.simplifiedTotalAmount,
    required this.savedTransactionsCount,
    required this.transactions,
  });

  factory DebtSimplificationResultModel.fromJson(Map<String, dynamic> json) {
    final list = (json['transactions'] as List<dynamic>? ?? [])
        .map((e) => SimplifiedTransactionModel.fromJson(e as Map<String, dynamic>))
        .toList();

    return DebtSimplificationResultModel(
      originalTransactionsCount: (json['originalTransactionsCount'] as num?)?.toInt() ?? 0,
      originalTotalAmount: (json['originalTotalAmount'] as num?)?.toDouble() ?? 0.0,
      simplifiedTransactionsCount: (json['simplifiedTransactionsCount'] as num?)?.toInt() ?? 0,
      simplifiedTotalAmount: (json['simplifiedTotalAmount'] as num?)?.toDouble() ?? 0.0,
      savedTransactionsCount: (json['savedTransactionsCount'] as num?)?.toInt() ?? 0,
      transactions: list,
    );
  }
}
