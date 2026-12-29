# Lộ Trình 2.0 · iPhone

Bản thử cho iPhone arm64 chạy iOS 17 trở lên. Mở Actions → LoTrinh iOS 17 → lần chạy thành công của nhánh release/2.0 → LoTrinh-iPhoneOnly. Giải nén ZIP để lấy LoTrinh.ipa. Tệp SignedComponents thiếu bản đồ và không dùng để cài.

## Cài đặt

Dùng [Sideloadly](https://sideloadly.io/) để ký IPA bằng tài khoản cá nhân cho iPhone của bạn. Giữ RouteLive nếu hồ sơ ký hỗ trợ tiện ích. Nếu công cụ báo lỗi cấp quyền riêng cho RouteLive, có thể bỏ tiện ích khi ký và dùng dẫn đường trong ứng dụng. Khi đó không có Live Activity. Tài khoản miễn phí thường phải ký lại sau 7 ngày. Giữ lại bản cũ và sao lưu dữ liệu cá nhân trước khi đổi định danh hoặc gỡ ứng dụng.

## Thử khi xe đang đỗ

1. Mở ứng dụng và cho phép vị trí chính xác khi sử dụng. Kiểm tra GPS và nút loa, ngưỡng cá nhân, thông báo.
2. Bấm **Chỉ cảnh báo** nếu không muốn đặt đích. Chọn đúng phương tiện. Bấm **Dừng** để ngừng cảnh báo nền.
3. Bấm **Ngoại tuyến**. Sau khi bản đồ mở, thử tìm tên đường, chạm bản đồ hoặc dán tọa độ. Chọn ô tô, xe máy hoặc đi bộ, kiểm tra các chặng rồi bắt đầu. Có thể thử với mạng đã tắt. Vị trí thực vẫn cần tín hiệu GPS.
4. Để so sánh tuyến, chọn đích rồi bấm **Tuyến Google Maps**. Google nhận tọa độ đích và phương tiện khi mở liên kết. Tuyến do Google hiển thị trong ứng dụng hoặc trình duyệt. Không nhập lại tuyến đó vào bản đồ Lộ Trình. Tuyến xe máy phụ thuộc vùng hỗ trợ.
5. Chế độ trực tuyến dùng Apple Maps hoặc gửi điểm đi và đến cho Valhalla khi chọn xe máy. Cập nhật dữ liệu qua Overpass có thể tắt trong cài đặt. Bản đồ và thông báo là thông tin tham khảo. Dữ liệu có thể thiếu, lỗi thời hoặc ở đường song song. Luôn kiểm tra biển thực tế.

## Màn hình xe

CarScene sử dụng chung phiên Drive trên iPhone. Để chạy trên xe cần [quyền CarPlay cho ứng dụng bản đồ](https://developer.apple.com/carplay/) và provisioning profile tương ứng. App/CarPlay.entitlements là cấu hình cho bản được Apple cấp quyền. Bản tự ký cá nhân không yêu cầu quyền này. Chưa kiểm thử phần cứng.

Android là dự án riêng. Trên điện thoại Android, mở ứng dụng, lưu tối đa 5 điểm bằng tên và tọa độ hoặc chia sẻ liên kết Apple Maps có ll. Trên Android Auto, chọn điểm để gửi yêu cầu dẫn đường tới ứng dụng tương thích. APK debug chỉ dùng thử, cần môi trường Android Auto chấp nhận ứng dụng thử nghiệm. Chưa có bộ định tuyến ngoại tuyến hay cảnh báo của iPhone trên Android.

## Dữ liệu và kiểm thử

Bản đồ Việt Nam từ nhánh release/1.7 và IPA 1.7 build 10. Xem App/Notices.txt về nguồn và giấy phép. Dữ liệu tĩnh có 863 mục camera, 50.564 điểm giao thông và 7.328 quy tắc sau khi lọc trùng. Bộ kiểm thử trong Tests bao gồm hướng xe, sai số GPS, mốc cảnh báo, tọa độ, liên kết Google, tìm kiếm, 30 tuyến trong 10 thành phố và Hà Nội – Hải Phòng. Workflow ghép Maps/part-* và xác minh SHA-256 trước khi đóng gói tài nguyên. Build trực tiếp riêng target Xcode không tự đóng gói các tệp này.
