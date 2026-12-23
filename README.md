# sbpipe — driver thiết bị ký tự trên Linux

Bài tập lớn môn **Lập trình điều khiển thiết bị**, học kỳ I năm học 2026–2027, Trường Đại học Công nghệ – ĐHQGHN.

Driver phát triển từ bài thực hành `simplebuf.c`. Hai thiết bị `/dev/sbpipe0` và `/dev/sbpipe1` có bộ đệm FIFO, mutex và hàng đợi đọc/ghi riêng. Mỗi lần ghi từ 1 đến 64 byte được thực hiện nguyên khối. Khi bộ đệm rỗng và đầu ghi cuối cùng đã đóng, `read()` trả về 0 (EOF). Driver hỗ trợ `O_NONBLOCK` và `poll()`. Tham số `capacity` tính theo byte cho mỗi thiết bị, mặc định 4096, tối thiểu 64.

## Cấu trúc project

| Đường dẫn | Nội dung |
|---|---|
| [driver/](driver/) | `sbpipe.c` là driver chính, `sbpipe_buggy.c` là bản cố ý ngủ khi giữ khóa. Makefile biên dịch cả hai module. |
| [tests/](tests/) | `test_suite.c` kiểm tra hành vi thiết bị, `test_stress.c` kiểm tra truy cập đồng thời bằng pthread. Hai chương trình dùng chung `test_common.h`. |
| [scripts/qemu.sh](scripts/qemu.sh) | Chạy trên máy chính để build, khởi động QEMU và thu log. |
| [scripts/run_tests.sh](scripts/run_tests.sh) | Chạy trong máy ảo để nạp/gỡ module, điều phối TC01–TC20 và kiểm tra nhật ký kernel. |
| [logs/](logs/) | Bốn tệp bằng chứng của lần chạy đạt 20/20 TC. |

## Môi trường kiểm thử

Lần chạy lưu trong `logs/` dùng QEMU x86-64, **4 CPU**, 768 MiB RAM và kernel Ubuntu **`7.0.0-42-generic`**. Máy chính cần Bash, GNU Make, GCC 13, kernel headers khớp với kernel khách, QEMU x86, BusyBox liên kết tĩnh, cpio, gzip và thư viện C để build tĩnh.

## Biên dịch và chạy trên QEMU

Chạy các lệnh từ thư mục gốc của project trên **máy chính**. Hai biến đầu chọn headers và ảnh kernel cho máy ảo. `KERNEL_CC` chọn GCC dùng để build module. TC01 kiểm tra cảnh báo trong log build nên cần dùng đúng bản GCC của kernel.

```bash
release=7.0.0-42-generic
export KDIR="/lib/modules/$release/build"
export KERNEL_IMAGE="/boot/vmlinuz-$release"
export KERNEL_CC=x86_64-linux-gnu-gcc-13
```

Trên máy đã dùng để kiểm thử, có thể chọn trực tiếp ảnh kernel có quyền đọc và GCC đã chuẩn bị sẵn nếu các tệp này còn trong thư mục tạm:

```bash
export KERNEL_IMAGE="/tmp/sbpipe.BfDOby17/image/boot/vmlinuz-$release"
export KERNEL_CC=/tmp/sbpipe.BfDOby17/gccpkg/usr/bin/x86_64-linux-gnu-gcc-13
```

<details>
<summary>Chuẩn bị lại kernel và GCC nếu thư mục tạm đã được dọn</summary>

Lấy ảnh kernel từ gói Ubuntu tương ứng:

```bash
scratch=$(mktemp -d)
(cd "$scratch" && apt-get download "linux-image-$release" && dpkg-deb -x ./*.deb image)
export KERNEL_IMAGE="$scratch/image/boot/vmlinuz-$release"
```

Với kernel `7.0.0-42-generic`, gói GCC cần khớp là `13.3.0-6ubuntu2~24.04.1`. Có thể lấy lại compiler trong thư mục tạm mới mà không thay GCC của hệ điều hành:

```bash
toolchain=$(mktemp -d)
base=https://snapshot.ubuntu.com/ubuntu/20261020T000000Z/pool/main/g/gcc-13
for pkg in gcc-13-x86-64-linux-gnu cpp-13-x86-64-linux-gnu; do
    deb="${pkg}_13.3.0-6ubuntu2~24.04.1_amd64.deb"
    wget -O "$toolchain/$deb" "$base/$deb" && dpkg-deb -x "$toolchain/$deb" "$toolchain/gccpkg" || break
done
export KERNEL_CC="$toolchain/gccpkg/usr/bin/x86_64-linux-gnu-gcc-13"
```

</details>

**Chạy toàn bộ 20 TC.** Chọn thư mục log mới để giữ bộ kết quả đã nộp trong `logs/`. Script tự build hai module và hai chương trình C, chạy test với quyền root bên trong guest rồi tắt máy ảo.

```bash
export LOG_DIR="$(mktemp -d)"
./scripts/qemu.sh
printf 'Mã thoát: %s\nThư mục log: %s\n' "$?" "$LOG_DIR"
```

**Chỉ biên dịch.** Khi cần lấy các tệp nhị phân để chép sang một guest có sẵn, dùng cùng cấu hình ở trên:

```bash
make -C driver KDIR="$KDIR" CC="$KERNEL_CC"
for name in test_suite test_stress; do
    cc -std=c11 -O2 -Wall -Wextra -Werror -pthread -static \
        "tests/$name.c" -o "tests/$name"
done
```

Khi chạy thủ công trong guest, giữ cấu trúc thư mục của project, gồm cả hai module trong `driver/`, hai chương trình trong `tests/`, `scripts/run_tests.sh` và `logs/build.log` ghi từ chính lượt build. Từ thư mục gốc trong guest, chạy `sudo sh scripts/run_tests.sh` khi các module đang được gỡ. Script tự thực hiện các lần nạp cho từng ca.

## Kết quả và cách đọc log

| Tệp | Nội dung cần đối chiếu |
|---|---|
| [build.log](logs/build.log) | Quá trình build module và kiểm tra cảnh báo ở TC01. |
| [final_test_run.log](logs/final_test_run.log) | Kết quả theo từng mã TC, số bản ghi ở TC17 và tổng kết `SUMMARY 20/20 PASS`, `SBPIPE_SUITE_EXIT=0`. |
| [final_dmesg_run.log](logs/final_dmesg_run.log) | Phiên bản kernel, mốc bắt đầu test và các sự kiện đăng ký, thu hồi thiết bị, từ chối `capacity` không hợp lệ. |
| [buggy_run.log](logs/buggy_run.log) | Đoạn console của TC05 trên bản cố ý lỗi trong TC18. |

TC01–TC04 kiểm tra build, đăng ký thiết bị, FIFO và thao tác trên luồng byte. TC05–TC14 kiểm tra chờ đọc/ghi, EOF, ghi nguyên khối, I/O không chặn, tín hiệu, con trỏ user lỗi và `poll()`. TC15–TC16 kiểm tra vòng đời file và tính độc lập giữa hai thiết bị. TC19 kiểm tra dung lượng; TC20 theo dõi lỗi kernel suốt lượt chạy.

**TC17 — stress test.** Trong 60 giây, 4 luồng ghi và 4 luồng đọc đã truyền **3.652.611 bản ghi** 64 byte, tương đương **233.767.104 byte**. Chương trình kiểm tra nội dung, mã luồng ghi và số thứ tự để xác nhận mỗi bản ghi xuất hiện đúng một lần.

**TC18 — phát hiện lỗi đồng thời.** Script chạy cùng TC05 trên driver đúng, trên bản giữ mutex trong lúc chờ, rồi trên driver đúng sau khi nạp lại. Ở bản lỗi, reader giữ khóa mà writer cần để ghi dữ liệu. Sau một giây, `read()` trả lỗi `ETIMEDOUT` (errno 110). Dòng `FAIL TC05` là kết quả dự kiến ở lượt này. Kết quả đối chứng được ghi trong console:

```text
PASS TC18 (TC05 normal=0 mutant=1 restored=0)
```
