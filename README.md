# SDMC NR3053 All-in-One Tool (v2)

Công cụ hỗ trợ mở khóa SSH, sao lưu phân vùng `Factory`, nạp bootloader (U-Boot FIP), hướng dẫn nạp **ImmortalWrt** qua Web Failsafe và tối ưu Wi-Fi Roaming (`802.11r/k/v`) + `SQM/cake` cho router **Viettel SDMC NR3053** (MediaTek MT7981 / Filogic 820) trên Windows.

> **Cảnh báo:** Việc ghi đè bootloader (U-Boot FIP) và nạp firmware bên thứ ba có rủi ro mất bảo hành hoặc brick thiết bị nếu thực hiện sai hoặc mất điện giữa chừng. Luôn giữ bản sao lưu `Factory` (`backups/`) và **không rút điện** khi đang ghi FIP/firmware.

---

## Tính năng chính

- **Tự động xin quyền Administrator** khi chạy `START.bat`.
- **Tự động cài đặt Python 3.12** (qua `winget` hoặc tải trực tiếp từ `python.org` chạy silent) nếu máy chưa có Python `>= 3.10`, đồng thời tự động nạp lại `PATH` và cài `requirements.txt`.
- **Kiểm tra SHA256** firmware (`*.fip`, `*.itb`) trước khi nạp.
- **Tự động sao lưu phân vùng `Factory` (2 MiB)** vào thư mục `backups/` trước khi ghi U-Boot FIP.
- **Tối ưu sau khi lên ImmortalWrt:**
  - Wi-Fi Roaming `802.11r/k/v`, band steering (`2.4GHz HE20` kênh 6, `5GHz HE80` kênh 36).
  - Hỗ trợ giữ nguyên SSID/mật khẩu hiện tại (`KEEP`).
  - SQM `cake` (`piece_of_cake.qos`) giảm bufferbloat.
- **Tránh lỗi SSH `known_hosts`** khi chuyển qua lại giữa ROM gốc và ImmortalWrt.

---

## Cấu trúc thư mục

```text
NR3053-Tool/
├── START.bat                      # File chạy chính (tự xin quyền Admin)
├── scripts/
│   ├── menu.ps1                   # Giao diện menu điều khiển v2
│   └── optimize_nr3053.sh         # Script tối ưu Wi-Fi + SQM/cake trên ImmortalWrt
├── firmware/
│   ├── immortalwrt-mediatek-filogic-viettel_nr3053-bl31-uboot.fip
│   ├── immortalwrt-mediatek-filogic-viettel_nr3053-squashfs-sysupgrade.itb
│   └── sha256sums
├── tools/
│   └── nr3053-tools/              # Công cụ unlock SSH (unlock_nr3053.py)
├── backups/                       # (Tạo tự động, bị gitignore) Lưu bản sao lưu Factory
└── logs/                          # (Tạo tự động, bị gitignore) Lưu log thao tác
```

---

## Yêu cầu trước khi sử dụng

- Máy tính chạy **Windows 10/11** (PowerShell 5.1+).
- Cáp mạng LAN kết nối trực tiếp máy tính với cổng LAN của router NR3053.
- Router đã Factory Reset (nhấn giữ nút Reset > 10 giây) nếu mở khóa SSH từ ROM gốc. Mật khẩu đăng nhập web mặc định là **Serial Number (S/N)** in dưới đáy router.
- *(Không bắt buộc cài sẵn)* **Python 3.10+**: tool sẽ tự động tải và cài **Python 3.12** nếu máy chưa có.

---

## Cách sử dụng

1. Tải hoặc clone repository về máy (ví dụ `E:\NR3053-Tool`).
2. Nhấp đúp vào **`START.bat`** (bấm **Yes** nếu Windows hỏi quyền Administrator).
3. Chọn chức năng tương ứng trong menu **`[0-8]`**:

| Phím | Chức năng | Mô tả |
| :--- | :--- | :--- |
| **`[1]`** | **ROM gốc → Trọn gói** | Kiểm tra SHA256 → Unlock SSH → Backup `Factory` → Ghi U-Boot FIP → Mở hướng dẫn nạp `.itb` qua Web Failsafe. |
| **`[2]`** | **Chỉ Unlock SSH** | Chạy `unlock_nr3053.py` để mở khóa SSH/Telnet từ ROM gốc (mật khẩu root sau unlock là `admin`). |
| **`[3]`** | **Đã có SSH → Backup + FIP** | Dành cho máy đã mở SSH sẵn: sao lưu `Factory`, ghi FIP và mở Web Failsafe. |
| **`[4]`** | **Đổi IP LAN ImmortalWrt** | Đổi nhanh IP LAN từ `192.168.1.1` sang `192.168.2.1` (hoặc IP tùy chọn) để tránh trùng mạng chính. |
| **`[5]`** | **Tối ưu Wi-Fi + SQM** | Đẩy và chạy `optimize_nr3053.sh` (802.11r/k/v + SQM `cake`). Nhấn Enter ở bước nhập SSID để giữ nguyên tên/mật khẩu Wi-Fi hiện tại. |
| **`[6]`** | **Nâng cấp ImmortalWrt** | Upload file `.itb` và chạy `sysupgrade` (tùy chọn giữ hoặc xóa cấu hình). |
| **`[7]`** | **Kiểm tra SHA256** | Đối chiếu mã băm SHA256 của file `.fip` và `.itb` với `firmware/sha256sums`. |
| **`[8]`** | **Đổi IP card LAN PC** | Chuyển nhanh giữa IP tĩnh `192.168.1.254/24` (dùng cho U-Boot Web Failsafe) và DHCP. |
| **`[0]`** | **Thoát** | Đóng chương trình. |

---

## Xử lý sự cố thường gặp

### 1. Lỗi `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!` khi SSH thủ công
Xảy ra do máy tính vẫn lưu SSH host key cũ của IP `192.168.1.1` trong `~/.ssh/known_hosts` (ví dụ từ ROM gốc trước khi flash ImmortalWrt).

- **Cách khắc phục:**
  ```bash
  ssh-keygen -R 192.168.1.1
  ```
  Sau đó SSH lại bình thường (`ssh root@192.168.1.1`, hoặc thêm `-o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa` nếu đang ở ROM gốc).

### 2. Không tải được `config.bin` tự động khi Unlock SSH
Một số bản firmware gốc không cho tải `config.bin` qua API. Hãy:
1. Đăng nhập giao diện web của router → vào mục **Sao lưu / Backup** → tải file `config.bin` về máy (mặc định tool sẽ tự kiểm tra `Downloads\config.bin`).
2. Chạy lại mục **`[2]`** (hoặc **`[1]`**) và dán đường dẫn tới file `config.bin` vừa tải.

### 3. Không vào được Web Failsafe sau khi ghi FIP
- Đảm bảo đã chuyển IP tĩnh của card mạng LAN về **`192.168.1.254` / subnet `255.255.255.0`** (có thể dùng mục **`[8]`**).
- Sau khi nạp xong `.itb` và router vào ImmortalWrt, nhớ chuyển card mạng về lại **DHCP**.

---

## Tham khảo

- Hướng dẫn nạp firmware: [quytttb/immortalwrt-mt798x-rebase](https://github.com/quytttb/immortalwrt-mt798x-rebase/blob/main/docs/huong-dan-nap-firmware.md)
- Công cụ mở khóa SSH: [quytttb/nr3053-tools](https://github.com/quytttb/nr3053-tools)
- Cấu hình tối ưu Wi-Fi & SQM: [hashcott Gist](https://gist.github.com/hashcott/68e337ac52f3410e6d19a177fb5bc1bf)
