import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../models/bill_line_item_model.dart';

/// Kết quả bóc tách hóa đơn thông minh từ OCR:
/// Trả về đúng danh sách các món ăn chính xác (chỉ lấy từng món ăn,
/// tự động loại bỏ toàn bộ phần tổng cộng, thuế VAT, tiền khách trả, tiền thừa ở bên dưới).
class ParsedBillResult {
  final double totalAmount; // Tổng tiền các món cộng lại
  final double subtotal; // Tiền hàng tạm tính
  final double vat; // Thuế VAT nếu có
  final double discount; // Giảm giá / chiết khấu nếu có
  final List<BillLineItem> items; // Danh sách món ăn chuẩn xác
  final String? billTitle; // Tiêu đề hóa đơn hoặc tên quán

  ParsedBillResult({
    required this.totalAmount,
    this.subtotal = 0.0,
    this.vat = 0.0,
    this.discount = 0.0,
    required this.items,
    this.billTitle,
  });
}

/// Bộ phân tích hóa đơn thông minh (Smart Bill OCR Parser)
/// Tự động ngắt (cutoff) khi gặp chân trang hóa đơn để CHỈ LẤY CÁC MÓN ĂN/UỐNG,
/// không bao giờ bốc nhầm các dòng: Tổng thành tiền, VAT, Tổng cộng, Tiền khách trả, Tiền thừa...
class BillOcrParser {
  // Regex nhận diện số tiền (ít nhất 3 chữ số, có phân tách hàng nghìn hoặc từ 1.000 trở lên)
  static final RegExp _amountRegex = RegExp(
    r'(?:^|[^\d.,])(\d{1,3}(?:[.,]\d{3})+|\d{4,})(?:\s*(?:đ|d|vnd|vnđ))?(?:$|[^\d.,])',
    caseSensitive: false,
  );

  // Regex nhận diện các dòng TIÊU ĐỀ & THÔNG TIN ĐẦU HÓA ĐƠN
  static final RegExp _headerKeywordRegex = RegExp(
    r'(hóa\s*đơn|hoá\s*đơn|phiếu|bill|invoice|receipt|sđt|điện\s*thoại|hotline|tel|phone|'
    r'địa\s*chỉ|address|ngày|giờ\s*vào|giờ\s*ra|bàn|table|khách\s*hàng|khách\s*lẻ|thu\s*ngân|'
    r'nhân\s*viên|cashier|pos365|kiotviet|cukcuk|ipos|sapo|wifi|mật\s*khẩu|password)',
    caseSensitive: false,
  );

  // Regex nhận diện TIÊU ĐỀ BẢNG CỘT (Tên hàng, en hàng, Đ.giá, SL, TT...)
  static final RegExp _tableHeaderRegex = RegExp(
    r'(?:^|[^\w])(tên\s*hàng|en\s*hàng|tên\s*món|mặt\s*hàng|đơn\s*giá|đ\.?giá|giá|số\s*lượng|\bsl\b|thành\s*tiền|\btt\b|\bstt\b|item|price|qty|amount)\b',
    caseSensitive: false,
  );

  /// Chuyển đổi chuỗi tiếng Việt có dấu thành không dấu để nhận diện từ khóa chính xác tuyệt đối
  static String removeDiacritics(String str) {
    var result = str.toLowerCase();
    result = result.replaceAll(RegExp(r'[àáạảãâầấậẩẫăằắặẳẵ]'), 'a');
    result = result.replaceAll(RegExp(r'[èéẹẻẽêềếệểễ]'), 'e');
    result = result.replaceAll(RegExp(r'[ìíịỉĩ]'), 'i');
    result = result.replaceAll(RegExp(r'[òóọỏõôồốộổỗơờớợởỡ]'), 'o');
    result = result.replaceAll(RegExp(r'[ùúụủũưừứựửữ]'), 'u');
    result = result.replaceAll(RegExp(r'[ỳýỵỷỹ]'), 'y');
    result = result.replaceAll(RegExp(r'[đ]'), 'd');
    return result;
  }

  /// Kiểm tra xem một dòng có phải là dòng tổng kết, thuế, thanh toán, tiền thừa hoặc footer không
  static bool isSummaryOrFooter(String text) {
    final clean = removeDiacritics(text.trim());

    // Các mẫu nhận diện chân trang & tổng kết hóa đơn (không dấu, an toàn với mọi lỗi font OCR)
    final summaryRegex = RegExp(
      r'(?:'
      r'\btong\s*(?:cong|tien|thanh\s*tien|thanh\s*toan|tam\s*tinh|hop|ket|\b)|'
      r'\bthanh\s*toan\b|'
      r'\bcan\s*thanh\s*toan\b|'
      r'\bphai\s*thanh\s*toan\b|'
      r'\btam\s*tinh\b|'
      r'\btien\s*hang\b|'
      r'\bcong\s*tien\b|'
      r'\bcong\s*hang\b|'
      r'\bvat\b|'
      r'v\.a\.t|'
      r'\bthue\b|'
      r'\bgtgt\b|'
      r'\btien\s*khach\b|'
      r'\bkhach\s*(?:tra|dua)\b|'
      r'\btien\s*(?:thua|thoi|tra\s*lai)\b|'
      r'\bchiet\s*khau\b|'
      r'\bgiam\s*gia\b|'
      r'\bkhuyen\s*mai\b|'
      r'\btien\s*mat\b|'
      r'\bchuyen\s*khoan\b|'
      r'\btich\s*luy\b|'
      r'\bdiem\s*thuong\b|'
      r'\bcam\s*on\b|'
      r'\bhen\s*gap\s*lai\b|'
      r'pos365|kiotviet|cukcuk|ipos|sapo|powered\s*by|'
      r'\btotal\b|\bsubtotal\b|\bcash\b|\bchange\b|\bbalance\b|\bdue\b|\bdiscount\b'
      r')',
      caseSensitive: false,
    );

    return summaryRegex.hasMatch(clean);
  }

  /// Phân tích hóa đơn từ RecognizedText của Google ML Kit (khuyên dùng vì có tọa độ 2D)
  static ParsedBillResult parseFromRecognizedText(RecognizedText recognizedText) {
    // 1. Tái cấu trúc văn bản theo hàng ngang dựa trên tọa độ bounding box 2D
    final spatiallyMergedLines = _reconstructLinesFromSpatialLayout(recognizedText);

    // Nếu không gom cụm được thì dùng raw text thông thường
    final lines = spatiallyMergedLines.isNotEmpty
        ? spatiallyMergedLines
        : recognizedText.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

    return parseLines(lines);
  }

  /// Phân tích từ raw string
  static ParsedBillResult parse(String rawText) {
    final lines = rawText
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    return parseLines(lines);
  }

  /// Thuật toán phân tích danh sách các dòng văn bản đã được sắp xếp
  static ParsedBillResult parseLines(List<String> rawLines) {
    // Tiền xử lý: loại bỏ các dòng rỗng
    final lines = rawLines.map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

    final items = <BillLineItem>[];
    String? detectedTitle;

    int autoIndex = 0;

    // Duyệt qua từng dòng để phân loại: Header, Summary, hay Item
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];

      // A. KIỂM TRA DÒNG TỔNG KẾT / THUẾ / TIỀN KHÁCH TRẢ / TIỀN THỪA / FOOTER
      if (isSummaryOrFooter(line)) {
        // ĐẶC BIỆT QUAN TRỌNG:
        // Một khi đã đọc được các món ăn ở phần trên, khi bắt gặp bất kỳ dòng tổng kết nào
        // (Tổng thành tiền, VAT, Tổng cộng, Tiền khách trả, Tiền thừa...), danh sách món ăn ĐÃ HẾT.
        // NGAY LẬP TỨC DỪNG QUÉT (BREAK) để loại bỏ 100% tất cả các dòng thanh toán bên dưới!
        if (items.isNotEmpty) {
          break;
        }
        continue;
      }

      // B. BỎ QUA TIÊU ĐỀ BẢNG (Tên hàng, Đ.giá, SL, TT...)
      if (_tableHeaderRegex.hasMatch(line)) {
        continue;
      }

      // C. BỎ QUA DÒNG THÔNG TIN QUÁN / NGÀY GIỜ / BÀN SỐ
      if (_headerKeywordRegex.hasMatch(line)) {
        if (detectedTitle == null && (line.toLowerCase().contains('hóa đơn') || line.toLowerCase().contains('hoá đơn'))) {
          detectedTitle = 'Hóa đơn ăn uống';
        }
        continue;
      }

      // D. BÓC TÁCH DÒNG MÓN ĂN THỰC SỰ
      // Một dòng món ăn hợp lệ phải có Tên món (chữ cái) và Số tiền
      final parsedItem = _parseItemFromLine(line);
      if (parsedItem != null) {
        items.add(
          BillLineItem(
            id: 'ocr-${DateTime.now().millisecondsSinceEpoch}-$autoIndex',
            name: parsedItem.name,
            price: parsedItem.price,
          ),
        );
        autoIndex++;
      } else {
        // Trường hợp tên món ở dòng hiện tại, giá tiền ở dòng kế tiếp (chỉ ghép khi dòng sau là giá tiền thuần túy)
        if (i + 1 < lines.length) {
          final nextLine = lines[i + 1];
          // Nếu dòng kế tiếp là summary hoặc header thì không ghép
          if (!isSummaryOrFooter(nextLine) &&
              !_tableHeaderRegex.hasMatch(nextLine) &&
              !_headerKeywordRegex.hasMatch(nextLine)) {
            // Kiểm tra: Dòng tiếp theo không được chứa chữ cái (tức không phải một món ăn độc lập khác)
            final nextHasLetters = nextLine.runes.any((r) => RegExp(r'[a-zA-Z\u00C0-\u1EF9]').hasMatch(String.fromCharCode(r)));
            final currentHasPrices = _findAllPrices(line).isNotEmpty;

            if (!currentHasPrices && !nextHasLetters) {
              final combinedLine = '$line $nextLine';
              final combinedItem = _parseItemFromLine(combinedLine);
              if (combinedItem != null) {
                items.add(
                  BillLineItem(
                    id: 'ocr-${DateTime.now().millisecondsSinceEpoch}-$autoIndex',
                    name: combinedItem.name,
                    price: combinedItem.price,
                  ),
                );
                autoIndex++;
                i++; // Bỏ qua dòng kế tiếp vì đã ghép
              }
            }
          }
        }
      }
    }

    // TỔNG BILL = TỔNG TIỀN CỦA CÁC MÓN NHẬN DIỆN ĐƯỢC
    final sumItems = items.fold(0.0, (sum, it) => sum + it.price);

    return ParsedBillResult(
      totalAmount: sumItems,
      subtotal: sumItems,
      vat: 0.0,
      discount: 0.0,
      items: items,
      billTitle: detectedTitle,
    );
  }

  /// Bóc tách một món ăn từ một dòng đơn lẻ:
  /// Ví dụ: "Sữa tươi đường đen 28,000 1 28,000"
  /// -> Tên: "Sữa tươi đường đen"
  /// -> Giá: 28000
  static ({String name, double price})? _parseItemFromLine(String line) {
    // Nếu dòng chứa từ khóa tổng kết, thuế, thanh toán thì bỏ qua ngay
    if (isSummaryOrFooter(line)) return null;

    // 1. Tìm tất cả các số tiền hợp lệ trong dòng
    final matches = _findAllPrices(line);
    if (matches.isEmpty) return null;

    // 2. Lấy vị trí số tiền đầu tiên xuất hiện trong dòng
    final firstMatch = matches.first;
    final lastMatch = matches.last;

    // Tên món là toàn bộ chuỗi nằm TRƯỚC số tiền đầu tiên
    var name = line.substring(0, firstMatch.start).trim();

    // Làm sạch tên món:
    // Loại bỏ tiền tố tiêu đề bảng nếu bị dính vào đầu: "en hàng", "tên hàng", "đ.giá", "sl", "tt", etc.
    name = name.replaceAll(
      RegExp(r'^(?:tên\s*hàng|en\s*hàng|mặt\s*hàng|đ\.?giá|đơn\s*giá|sl|số\s*lượng|tt|stt|item|price|qty|amount)[\s\d:.,/|-]*', caseSensitive: false),
      '',
    ).trim();

    // Loại bỏ số thứ tự đầu dòng: "1.", "1)", "01 ", "1 "
    name = name.replaceFirst(RegExp(r'^\d{1,2}[.)\s]+'), '').trim();
    // Loại bỏ các ký tự phân cách còn sót
    name = name.replaceFirst(RegExp(r'^[-\s•*]+'), '').trim();
    // Loại bỏ x1, x2 ở cuối tên món
    name = name.replaceAll(RegExp(r'[xX]\s*\d+\s*$'), '').trim();

    // Giá món: Ưu tiên số tiền cuối cùng của dòng (Thành tiền TT)
    final price = lastMatch.value;

    // KIỂM TRA ĐIỀU KIỆN MÓN HỢP LỆ:
    // - Tên món phải có ít nhất 2 ký tự
    // - Tên món phải chứa chữ cái (không thể chỉ là số hay ngày tháng)
    // - Giá món phải >= 1.000 đ
    final hasLetters = name.runes.any((r) {
      final ch = String.fromCharCode(r);
      return RegExp(r'[a-zA-Z\u00C0-\u1EF9]').hasMatch(ch);
    });

    if (!hasLetters || name.length < 2 || price < 1000) {
      return null;
    }

    // Không chấp nhận tên món là các từ khóa hệ thống, tổng kết hay tiêu đề
    if (isSummaryOrFooter(name) ||
        _headerKeywordRegex.hasMatch(name) ||
        _tableHeaderRegex.hasMatch(name)) {
      return null;
    }

    return (name: name, price: price);
  }

  /// Gom cụm các dòng theo tọa độ không gian 2D (Spatial Layout Clustering)
  static List<String> _reconstructLinesFromSpatialLayout(RecognizedText recognizedText) {
    final allLines = <TextLine>[];
    for (final block in recognizedText.blocks) {
      allLines.addAll(block.lines);
    }

    if (allLines.isEmpty) return [];

    // Tính chiều cao trung bình của một dòng
    double totalHeight = 0;
    for (final line in allLines) {
      totalHeight += line.boundingBox.height;
    }
    final avgHeight = totalHeight / allLines.length;
    // Ngưỡng dung sai trục Y chặt chẽ hơn để tránh dính dòng tiêu đề cột vào dòng đầu tiên của món
    final yTolerance = (avgHeight * 0.35).clamp(4.0, 12.0);

    // Sắp xếp các dòng từ trên xuống dưới theo trục Y
    allLines.sort((a, b) => a.boundingBox.top.compareTo(b.boundingBox.top));

    final clusters = <List<TextLine>>[];

    for (final line in allLines) {
      final lineCenterY = (line.boundingBox.top + line.boundingBox.bottom) / 2;
      bool added = false;

      for (final cluster in clusters) {
        final clusterCenterY = cluster
                .map((l) => (l.boundingBox.top + l.boundingBox.bottom) / 2)
                .reduce((a, b) => a + b) /
            cluster.length;

        if ((lineCenterY - clusterCenterY).abs() <= yTolerance) {
          cluster.add(line);
          added = true;
          break;
        }
      }

      if (!added) {
        clusters.add([line]);
      }
    }

    // Trong mỗi hàng ngang, sắp xếp từ trái sang phải (X tăng dần) và nối chuỗi
    final mergedLines = <String>[];
    for (final cluster in clusters) {
      cluster.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
      final lineText = cluster.map((l) => l.text.trim()).join(' ');
      if (lineText.isNotEmpty) {
        mergedLines.add(lineText);
      }
    }

    return mergedLines;
  }

  /// Tìm tất cả các số tiền hợp lệ trong dòng kèm vị trí start/end
  static List<({double value, int start, int end})> _findAllPrices(String line) {
    final results = <({double value, int start, int end})>[];

    // Tìm các chuỗi khớp với định dạng số tiền
    final matches = _amountRegex.allMatches(line);
    for (final m in matches) {
      final raw = m.group(1);
      if (raw == null) continue;

      final cleaned = raw.replaceAll(RegExp(r'[.,]'), '');
      final val = double.tryParse(cleaned);
      if (val != null && val >= 1000) {
        results.add((value: val, start: m.start, end: m.end));
      }
    }

    return results;
  }
}
