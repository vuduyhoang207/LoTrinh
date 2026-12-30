# Lộ Trình 2.0 · iPhone · build 23

Bản thử cho iPhone arm64 chạy iOS 17 trở lên. Mở Actions → LoTrinh iOS 17 → lần chạy thành công của nhánh release/2.0 → LoTrinh-iPhoneOnly. Giải nén ZIP để lấy LoTrinh.ipa. Tệp SignedComponents thiếu bản đồ và không dùng để cài.

## Cài đặt

Dùng [Sideloadly](https://sideloadly.io/) để ký IPA bằng tài khoản cá nhân cho iPhone của bạn. Giữ RouteLive nếu hồ sơ ký hỗ trợ tiện ích. Nếu công cụ báo lỗi cấp quyền riêng cho RouteLive, có thể bỏ tiện ích khi ký và dùng dẫn đường trong ứng dụng. Khi đó không có Live Activity. Tài khoản miễn phí thường phải ký lại sau 7 ngày. Giữ lại bản cũ và sao lưu dữ liệu cá nhân trước khi đổi định danh hoặc gỡ ứng dụng.

## Chọn tuyến miễn phí trên iPhone

Build 23 mở trực tiếp bản đồ OpenStreetMap Việt Nam. Bản này không gắn khóa API, không chứa Google Navigation SDK và không dùng dịch vụ tính tuyến trả phí của Google. Tệp GoogleNavigationView.swift của bản trước không nằm trong target iOS.

1. Khi đang dừng xe, cho phép dùng vị trí chính xác. Chờ GPS xác định vị trí.
2. Tìm tên đường, dán tọa độ hoặc chạm bản đồ. Có thể dùng liên kết Apple Maps hoặc Google Maps chứa tọa độ rõ ràng. Liên kết rút gọn không được giải mã ngoại tuyến.
3. Chọn ô tô, xe máy hoặc đi bộ. Chạm từng thẻ để so sánh thời gian và quãng đường. Ứng dụng lọc những tuyến đi vòng quá xa hoặc trùng lặp nhiều, nên một số hành trình chỉ có một tuyến.
4. Trong sơ đồ, màu xanh ngọc là tuyến đang chọn. Chấm xanh dương là đầu tuyến, chấm đỏ là cuối tuyến. Chọn **Xem đường phố** để phóng to và kéo bản đồ. Chọn **Toàn tuyến** để quay lại.
5. Xem **Các chặng**, kiểm tra đường hạn chế và nhấn **Bắt đầu**. Ứng dụng dùng GPS để tính lại một tuyến khi xác định đã đi lệch. Nếu chỉ cần thông báo khi di chuyển, dùng **Chỉ cảnh báo** từ màn hình tìm kiếm.
6. Muốn tìm cửa hàng hoặc địa chỉ chi tiết, có thể chuyển sang **Trực tuyến** và dùng tìm kiếm Apple Maps. Khi đã chọn điểm, bấm **Tính tuyến ngoại tuyến** để giữ đích và quay về bản đồ Việt Nam.

Thời gian dự kiến dựa trên loại đường và phương tiện. Không có tình trạng ùn tắc trực tiếp trong chế độ ngoại tuyến. Tên đường, camera, lệnh cấm rẽ và hạn chế theo giờ có thể thiếu hoặc lỗi thời. Ưu tiên biển báo và điều kiện thực tế. Chế độ trực tuyến có thể dùng dữ liệu di động, Apple Maps, Valhalla cho xe máy và Overpass cho cập nhật camera. Nếu chỉ muốn dùng dữ liệu trong máy, giữ chế độ ngoại tuyến.

## Màn hình xe

CarScene sử dụng chung phiên Drive trên iPhone. Để chạy trên xe cần [quyền CarPlay cho ứng dụng bản đồ](https://developer.apple.com/carplay/) và provisioning profile tương ứng. App/CarPlay.entitlements là cấu hình cho bản được Apple cấp quyền. Bản tự ký cá nhân không yêu cầu quyền này. Chưa kiểm thử phần cứng.

Android là dự án riêng. Trên điện thoại Android, mở ứng dụng, lưu tối đa 5 điểm bằng tên và tọa độ hoặc chia sẻ liên kết Apple Maps có ll. Trên Android Auto, chọn điểm để gửi yêu cầu dẫn đường tới ứng dụng tương thích. APK debug chỉ dùng thử, cần môi trường Android Auto chấp nhận ứng dụng thử nghiệm. Chưa có bộ định tuyến ngoại tuyến hay cảnh báo của iPhone trên Android.

## Dữ liệu và kiểm thử

Bản đồ Việt Nam từ nhánh release/1.7 và IPA 1.7 build 10. Xem App/Notices.txt về nguồn và giấy phép. Dữ liệu tĩnh có 863 mục camera, 50.564 điểm giao thông và 7.328 quy tắc sau khi lọc trùng. Bộ kiểm thử trong Tests bao gồm hướng xe, sai số GPS, mốc cảnh báo, tọa độ, liên kết chứa tọa độ, tìm kiếm, 30 tuyến trong 10 thành phố và Hà Nội – Hải Phòng. Workflow ghép Maps/part-* và xác minh SHA-256 trước khi đóng gói tài nguyên. Build trực tiếp riêng target Xcode không tự đóng gói các tệp này.
