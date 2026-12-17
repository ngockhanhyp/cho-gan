# Khôi phục ghim cũ

Chạy lần lượt location_sync, recover_locations, match_locations một lần. Các điểm tham chiếu dùng ranh giới phường xã 2025 của Hà Nội và Bắc Ninh từ [dữ liệu GIS Việt Nam](https://github.com/LyondVa/vietnam-geojson-data). Dùng tâm phần giao của ô tọa độ 0,01 độ và phường xã, hoặc một điểm bên trong khi tâm nằm ngoài. Tin thiếu cả ô dùng điểm đại diện phường xã.

Nếu có duy nhất một địa điểm của chính người bán khớp ô và khớp phường xã, chỉ lưu ghim đã dịch 150–250 m. Mọi kết quả đều là ước tính, trả về legacy cho ứng dụng cũ. Không dùng làm địa chỉ hẹn. Nhiều tin có thể trùng ghim.

## Hoàn tác phần ước tính

Trong một giao dịch, khóa ghi listings rồi recovered_map_pins. Đặt pickup_lat và pickup_lng về NULL chỉ cho các tin còn bản ghi area_estimate khớp chủ tin, khu vực và cặp base_lat, base_lng, đồng thời chưa có stage_map_places. Trigger sẽ xóa ước tính tương ứng. Xóa các hàng ước tính còn lại trong private.recovered_map_pins. Kiểm tra số lượng trước khi commit. Giữ bảng rỗng để hàm đọc tự quay về cách hiển thị ghim cũ. Không thao tác với tọa độ gốc.
