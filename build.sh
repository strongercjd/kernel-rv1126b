#!/bin/bash
set -e  # 任意命令失败直接退出脚本，防止错误继续执行

# 配置全局变量，统一管理路径
# 定位自身目录，避免硬编码用户名（比 u-boot/build.sh 更健壮）
KERNEL_DIR="$(cd "$(dirname "$0")" && pwd)"
SDK_DIR="$(cd "${KERNEL_DIR}/.." && pwd)"

# 交叉编译工具链（aarch64，与 .config 的 CONFIG_ARM64=y 对应）
TOOLCHAIN_BIN="${SDK_DIR}/rk-aarch64-toolchain/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu/bin"
CROSS_COMPILE="${TOOLCHAIN_BIN}/aarch64-none-linux-gnu-"

# 内核编译参数
ARCH=arm64
DEFCONFIG=rv1126b_defconfig
# DTS 名（不带 .dtb 后缀），现有 resource.img / boot.img 产物即为此板型
DTS=rv1126b-eco
CPU_JOB=$(nproc)

# 工具链路径校验
if [ ! -x "${CROSS_COMPILE}gcc" ]; then
    echo "ERROR: 交叉编译工具链不存在或不可执行：${CROSS_COMPILE}gcc"
    exit 1
fi

# rkbin/tools/mkimage：打包 FIT boot.img 时 scripts/mkimg 会调用
# resource.img 由内核自己编译的 scripts/resource_tool 生成，不依赖 rkbin
RKBIN="${KERNEL_DIR}/rkbin"
RKBIN_TOOLS="${RKBIN}/tools"
if [ ! -x "${RKBIN_TOOLS}/mkimage" ]; then
    echo "ERROR: 找不到 mkimage：${RKBIN_TOOLS}/mkimage"
    exit 1
fi
export PATH="${RKBIN_TOOLS}:${PATH}"

# 函数：kernel 完整编译
# 对应 SDK 的: make ${DTS}.img  (arch/arm64/Makefile 的 %.img 模式规则)
#   -> 编译 Image.lz4 + rockchip/${DTS}.dtb + modules
#   -> scripts/mkimg 用 resource_tool 打 resource.img、用 boot.its 打 FIT boot.img
function build_kernel() {
    cd "${KERNEL_DIR}"

    echo "==================== 1) 配置 ${DEFCONFIG} ===================="
    make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} ${DEFCONFIG}

    echo "==================== 2) 编译 kernel (Image.lz4 + dtb + modules) 并打包 ===================="
    # BOOT_ITS 指向根目录的 boot.its，使 scripts/mkimg 走 make_fit_boot_img 分支，
    # 生成与现有产物一致的 FIT 格式 boot.img（magic d00d feed）。
    export BOOT_ITS=boot.its
    make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} ${DTS}.img -j${CPU_JOB}

    echo "==================== 3) 编译产物 ===================="
    ls -lh boot.img zboot.img resource.img 2>/dev/null
    echo "--- kernel image ---"
    ls -lh arch/${ARCH}/boot/Image arch/${ARCH}/boot/Image.lz4 2>/dev/null
    echo "--- dtb ---"
    ls -lh arch/${ARCH}/boot/dts/rockchip/${DTS}.dtb 2>/dev/null

    echo "==================== 完成 ===================="
}

# 函数：清理编译产物
function clean_kernel() {
    cd "${KERNEL_DIR}"
    echo "==================== 清理 kernel 编译产物 ===================="
    make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} distclean
    # arch/arm64/Makefile 的 CLEAN_FILES 已含 boot.img/kernel.img/resource.img/zboot.img，
    # 这里再保险清一次根目录残留。
    rm -f boot.img zboot.img resource.img kernel.img
    rm -rf out
    echo "==================== 清理完成 ===================="
}

# 入参判断，支持多种操作
case "$1" in
    build)
        build_kernel
        ;;
    clean)
        clean_kernel
        ;;
    rebuild)
        clean_kernel
        build_kernel
        ;;
    help|"")
        echo "使用方法："
        echo "  $0 build    配置 defconfig 并编译，生成 boot.img / zboot.img / resource.img"
        echo "  $0 clean    清理编译产物（make distclean）"
        echo "  $0 rebuild  先清理再完整重新编译（推荐）"
        echo ""
        echo "可配置变量（默认值见脚本顶部）：ARCH=${ARCH} DEFCONFIG=${DEFCONFIG} DTS=${DTS}"
        exit 0
        ;;
    *)
        echo "未知参数 $1，执行 $0 help 查看用法"
        exit 1
        ;;
esac
