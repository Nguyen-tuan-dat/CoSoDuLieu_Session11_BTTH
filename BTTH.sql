CREATE DATABASE RikkeiClinicDB;
USE RikkeiClinicDB;

/* 

PHẦN A: PHÂN TÍCH & THIẾT KẾ HỆ THỐNG XỬ LÝ ĐƠN THUỐC )


1. PHÂN TÍCH DỮ LIỆU ĐẦU VÀO/ĐẦU RA (I/O):

- THAM SỐ ĐẦU VÀO (IN): 
    + p_patient_id (Mã bệnh nhân): Để xác định hóa đơn cần cộng nợ.
    + p_medicine_id (Mã thuốc): Để truy xuất giá và kiểm tra tồn kho.
    + p_quantity (Số lượng): Số lượng thuốc cần cấp phát.
    + p_discount_code (Mã giảm giá): Chuỗi ký tự để xác định mức ưu đãi.

- THAM SỐ ĐẦU RA (OUT): 
    + p_status_msg (Thông báo trạng thái): 
    + LÝ DO: Sử dụng loại tham số OUT để hệ thống có thể trả về thông điệp văn bản trực tiếp 
      cho Frontend/Backend (ví dụ: "Kho không đủ thuốc"). Điều này giúp người dùng nhận diện 
      lỗi ngay lập tức mà không cần viết thêm các hàm kiểm tra phụ phức tạp.

2. THIẾT KẾ LUỒNG XỬ LÝ LOGIC (LOGIC FLOW):

- Bước 1 (Tra cứu): Sử dụng câu lệnh SELECT ... INTO để lấy đơn giá thuốc (v_price) và 
  số lượng tồn kho hiện tại (v_stock) từ bảng Medicines dựa trên p_medicine_id.
- Bước 2 (Kiểm tra điều kiện): So sánh p_quantity với v_stock. Nếu kho không đủ, gán 
  thông báo lỗi và thoát sớm (Early Exit) để bảo vệ dữ liệu.
- Bước 3 (Tính toán trung gian): Sử dụng BIẾN CỤC BỘ (Local Variables) để thực hiện tính toán:
    + v_total = p_quantity * v_price (Tính thành tiền gốc).
- Bước 4 (Áp dụng chính sách): Kiểm tra p_discount_code. Nếu khớp 'NV-RIKKEI', 
  cập nhật v_total = v_total * 0.5.
- Bước 5 (Cập nhật đồng bộ): Thực hiện hai lệnh UPDATE liên tiếp:
    + Trừ kho thuốc.
    + Cộng dồn tổng nợ vào hóa đơn bệnh nhân.
- Bước 6 (Kết thúc): Gán thông báo "Thành công" và hoàn tất thủ tục.

3. SỬ DỤNG BIẾN CỤC BỘ (LOCAL VARIABLES):
- v_price, v_stock: Lưu thông tin thuốc tạm thời từ Database để kiểm tra logic.
- v_total: Lưu số tiền sau khi đã áp mã giảm giá trước khi thực hiện cộng dồn vào bảng nợ.
*/

-- PHẦN B: TRIỂN KHAI 

-- 1. Khởi tạo cấu trúc bảng mẫu phục vụ kiểm thử
CREATE TABLE  Medicines (
    medicine_id INT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    price DECIMAL(18,2) NOT NULL,
    stock INT NOT NULL DEFAULT 0
);

CREATE TABLE Patient_Invoices (
    patient_id INT PRIMARY KEY,
    total_due DECIMAL(18,2) NOT NULL DEFAULT 0
);

-- 2. Chèn dữ liệu mẫu 
INSERT INTO Medicines (medicine_id, name, price, stock) VALUES 
(1, 'Amoxicillin 500mg', 10000, 50),
(2, 'Paracetamol 500mg', 2000, 100);

INSERT INTO Patient_Invoices (patient_id, total_due) VALUES 
(101, 0),
(102, 50000);

-- 3. Tạo Procedure xử lý đơn thuốc
DROP PROCEDURE IF EXISTS ProcessPrescription;

DELIMITER //

CREATE PROCEDURE ProcessPrescription(
    IN p_patient_id INT,
    IN p_medicine_id INT,
    IN p_quantity INT,
    IN p_discount_code VARCHAR(20),
    OUT p_status_msg VARCHAR(255)
)
BEGIN
    -- Khai báo biến cục bộ (Local Variables)
    DECLARE v_price DECIMAL(18,2);
    DECLARE v_stock INT;
    DECLARE v_total DECIMAL(18,2);

    -- Lấy thông tin giá và tồn kho
    SELECT price, stock INTO v_price, v_stock 
    FROM Medicines 
    WHERE medicine_id = p_medicine_id;

    -- BƯỚC 1: Kiểm tra lỗi "Out of stock" (Chặn đứng giao dịch nếu thiếu hàng)
    IF v_stock < p_quantity THEN
        SET p_status_msg = 'Thất bại: Kho không đủ thuốc';
        
    ELSE
        -- BƯỚC 2: Tính thành tiền gốc
        SET v_total = p_quantity * v_price;

        -- BƯỚC 3: Áp dụng mã giảm giá (Nếu có)
        -- Chống mã rác: Nếu code NULL hoặc sai, logic IF sẽ bỏ qua và tính giá gốc
        IF p_discount_code = 'NV-RIKKEI' THEN
            SET v_total = v_total * 0.5;
        END IF;

        -- BƯỚC 4: Cập nhật dữ liệu đồng thời
        -- Trừ kho thuốc
        UPDATE Medicines 
        SET stock = stock - p_quantity 
        WHERE medicine_id = p_medicine_id;

        -- Cộng dồn nợ cho bệnh nhân
        UPDATE Patient_Invoices 
        SET total_due = total_due + v_total 
        WHERE patient_id = p_patient_id;

        -- Thông báo thành công
        SET p_status_msg = 'Thành công: Đã xử lý đơn thuốc';
    END IF;
END //

DELIMITER ;

-- KỊCH BẢN KIỂM THỬ 
-- 1 Kê đơn bình thường không có mã giảm giá
CALL ProcessPrescription(101, 1, 10, NULL, @msg1);
SELECT @msg1 AS 'Thông báo', total_due AS 'Tổng nợ BN 101' FROM Patient_Invoices WHERE patient_id = 101;

-- 2 Kê đơn có mã giảm giá NV-RIKKEI (Giảm 50%)
CALL ProcessPrescription(101, 1, 10, 'NV-RIKKEI', @msg2);
SELECT @msg2 AS 'Thông báo', total_due AS 'Tổng nợ BN 101' FROM Patient_Invoices WHERE patient_id = 101;

-- 3 Kê đơn vượt quá số lượng tồn kho (Bẫy Out of stock)
CALL ProcessPrescription(101, 1, 100, 'NV-RIKKEI', @msg3);
SELECT @msg3 AS 'Thông báo';