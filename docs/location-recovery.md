# Khôi phục ghim cũ

Chạy lần lượt location_sync, recover_locations, match_locations một lần. Các điểm tham chiếu dùng ranh giới phường xã 2025 của Hà Nội và Bắc Ninh từ [dữ liệu GIS Việt Nam](https://github.com/LyondVa/vietnam-geojson-data). Dùng tâm phần giao của ô tọa độ 0,01 độ và phường xã, hoặc một điểm bên trong khi tâm nằm ngoài. Tin thiếu cả ô dùng điểm đại diện phường xã.

Nếu có duy nhất một địa điểm của chính người bán khớp ô và khớp phường xã, vị trí đăng ký được lưu riêng, làm tròn sáu chữ số và dùng làm ghim chính xác theo yêu cầu chủ Passy. Bản ghi private.restored_registered_locations giữ kết quả khôi phục; private.stage_map_places cung cấp ghim cho bản đồ. Những tin không khớp duy nhất vẫn dùng ghim ước tính. Không dùng dữ liệu ước tính làm địa chỉ hẹn.

## Hoàn tác phần ước tính

Trong một giao dịch, khóa ghi listings rồi recovered_map_pins. Đặt pickup_lat và pickup_lng về NULL chỉ cho các tin còn bản ghi area_estimate khớp chủ tin, khu vực và cặp base_lat, base_lng, đồng thời chưa có stage_map_places. Trigger sẽ xóa ước tính tương ứng. Xóa các hàng ước tính còn lại trong private.recovered_map_pins. Kiểm tra số lượng trước khi commit. Giữ bảng rỗng để hàm đọc tự quay về cách hiển thị ghim cũ. Không thao tác với tọa độ gốc.
