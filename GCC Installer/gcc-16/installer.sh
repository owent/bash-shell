#!/bin/bash

# ======================================= 配置 =======================================
BUILD_TARGET_COMPOMENTS=""
COMPOMENTS_M4_VERSION=latest
COMPOMENTS_MAKE_VERSION=4.4.1
COMPOMENTS_AUTOCONF_VERSION=latest
COMPOMENTS_AUTOMAKE_VERSION=1.20
COMPOMENTS_LIBTOOL_VERSION=2.6.2
COMPOMENTS_PKGCONFIG_VERSION=0.29.2
COMPOMENTS_GMP_VERSION=6.3.0
COMPOMENTS_MPFR_VERSION=4.2.2
COMPOMENTS_MPC_VERSION=1.4.1
# See https://gcc.gnu.org/pub/gcc/infrastructure/
COMPOMENTS_ISL_VERSION=0.27
COMPOMENTS_LIBATOMIC_OPS_VERSION=7.10.0
COMPOMENTS_BDWGC_VERSION=8.2.12
# According to https://gcc.gnu.org/install/prerequisites.html
# Bootstrap gcc with a middle version if local version is too low
# Last successful version is 14.2.0
COMPOMENTS_BOOTSTRAP_GCC_VERSION=12.4.0
COMPOMENTS_GCC_VERSION=16.2.0
COMPOMENTS_INTERNAL_GLIBC_VERSION=2.44
COMPOMENTS_BISON_VERSION=3.8.2
# binutils 2.40+ add --with-zstd=$INSTALL_PREFIX_PATH, maybe need env CXXFLAGS="-fpermissive"
COMPOMENTS_BINUTILS_STAGE1_VERSION=2.41
COMPOMENTS_BINUTILS_VERSION=2.47
# openssl 4.x removes OPENSSL_sk_set_thunks which is still used by python 3.15, so we use the latest 3.5 LTS here
COMPOMENTS_OPENSSL_VERSION=3.5.9
COMPOMENTS_ZLIB_VERSION=1.4
COMPOMENTS_LIBFFI_VERSION=3.8.2
COMPOMENTS_NCURSES_VERSION=6.6
COMPOMENTS_LIBEXPAT_VERSION=2.11.0
COMPOMENTS_LIBXCRYPT_VERSION=4.5.2
COMPOMENTS_GDBM_VERSION=latest
COMPOMENTS_READLINE_VERSION=8.3
# python 的 sqlite3 模块用的库。用的是带 configure 脚本的 "autoconf" 源码包，版本号是去掉点的 3540100 (即 3.54.1)，
# sqlite.org 上的目录是发布年份
COMPOMENTS_SQLITE_VERSION=3540100
COMPOMENTS_SQLITE_URL="https://www.sqlite.org/2026/sqlite-autoconf-$COMPOMENTS_SQLITE_VERSION.tar.gz"
# python 的 bz2 模块用的库
COMPOMENTS_BZIP2_VERSION=1.0.8
# python 的 _decimal 模块用的库。python 3.15 起源码里不再带 libmpdec(configure 默认 --with-system-libmpdec)，
# 系统里没有 mpdecimal 时 decimal 会退化成没有 C 加速的纯 Python 实现
COMPOMENTS_MPDECIMAL_VERSION=4.0.1
COMPOMENTS_MPDECIMAL_URL="https://www.bytereef.org/software/mpdecimal/releases/mpdecimal-$COMPOMENTS_MPDECIMAL_VERSION.tar.gz"
# distcc 3.4 use distutils which is removed from python 3.12.2, we use python 3.11 by now
COMPOMENTS_PYTHON_VERSION=3.15.2
# PyYAML 和 python 一起装进工具链，LLVM Installer 编译 libc 时要用它的 yaml 模块
COMPOMENTS_PYYAML_VERSION=6.0.4
COMPOMENTS_GDB_VERSION=18.1
COMPOMENTS_GLOBAL_VERSION=6.7
COMPOMENTS_LIBICONV_VERSION=1.19.1
COMPOMENTS_XZ_VERSION=5.8.4
COMPOMENTS_ZSTD_VERSION=1.6.0
COMPOMENTS_LZ4_VERSION=1.11.1
# mold 3.x is rewritten in Rust and can not be built by cmake any more, 2.42.1 is the last version of C++
COMPOMENTS_MOLD_VERSION=2.42.1
# 大多数发行版并没有开启 libssp , 开启会导致需要增加链接选项 -fstack-protector-all
# 为了兼容性考虑我们默认也不开
if [[ "x$COMPOMENTS_LIBSSP_ENABLE" == "x" ]]; then
  COMPOMENTS_LIBSSP_ENABLE=0
fi

if [[ "owent$COMPOMENTS_GDB_STATIC_BUILD" == "owent" ]]; then
  COMPOMENTS_GDB_STATIC_BUILD=0
fi

if [[ -z "$REPOSITORY_MIRROR_URL_GNU" ]]; then
  REPOSITORY_MIRROR_URL_GNU="https://ftp.gnu.org/gnu"
  # REPOSITORY_MIRROR_URL_GNU=http://mirrors.tencent.com/gnu
fi
if [[ -z "$REPOSITORY_MIRROR_URL_GITHUB" ]]; then
  REPOSITORY_MIRROR_URL_GITHUB="https://github.com"
  # REPOSITORY_MIRROR_URL_GITHUB=https://mirrors.tencent.com/github.com
fi

PREFIX_DIR=/usr/local/gcc-$COMPOMENTS_GCC_VERSION
# ======================= 非交叉编译 =======================
BUILD_TARGET_CONF_OPTION=""
BUILD_OTHER_CONF_OPTION=""
BUILD_DOWNLOAD_ONLY=0
if [[ -z "$BUILD_WITH_INTERNAL_GLIBC" ]]; then
  BUILD_WITH_INTERNAL_GLIBC=0
fi

# ======================= 交叉编译配置示例(暂不可用) =======================
# BUILD_TARGET_CONF_OPTION="--target=arm-linux --enable-multilib --enable-interwork --disable-shared"
# BUILD_OTHER_CONF_OPTION="--disable-shared"

# ======================================= 检测 =======================================

# ======================= 检测完后等待时间 =======================
CHECK_INFO_SLEEP=3

# ======================= 安装目录初始化/工作目录清理 =======================
while getopts "dp:cht:u:g:ln" OPTION; do
  case $OPTION in
  p)
    PREFIX_DIR="$OPTARG"
    ;;
  c)
    rm -rf $(ls -A -d -p * | grep -E "(.*)/$" | grep -v "addition/")
    echo -e "\\033[32;1mnotice: clear work dir(s) done.\\033[39;49;0m"
    exit 0
    ;;
  d)
    BUILD_DOWNLOAD_ONLY=1
    echo -e "\\033[32;1mDownload mode.\\033[39;49;0m"
    ;;
  h)
    echo "usage: $0 [options] -p=prefix_dir -c -h"
    echo "options:"
    echo "-p [prefix_dir]             set prefix directory."
    echo "-c                          clean build cache."
    echo "-d                          download only."
    echo "-h                          help message."
    echo "-t [build target]           set build target(m4 autoconf automake libtool pkgconfig gmp mpfr mpc isl xz zstd lz4 zlib libiconv libffi gcc bison binutils make openssl readline ncurses libexpat libxcrypt gdbm sqlite bzip2 mpdecimal gdb libatomic_ops bdw-gc global mold)."
    echo "-u [compoment option]       add dependency compoments build options."
    echo "-g [gnu option]             add gcc,binutils,gdb build options."
    echo "-n                          print toolchain version and exit."
    exit 0
    ;;
  t)
    BUILD_TARGET_COMPOMENTS="$BUILD_TARGET_COMPOMENTS $OPTARG"
    ;;
  u)
    BUILD_OTHER_CONF_OPTION="$BUILD_OTHER_CONF_OPTION $OPTARG"
    ;;
  g)
    BUILD_TARGET_CONF_OPTION="$BUILD_TARGET_CONF_OPTION $OPTARG"
    ;;
  l)
    BUILD_WITH_INTERNAL_GLIBC=1
    ;;
  n)
    echo $COMPOMENTS_GCC_VERSION
    exit 0
    ;;
  ?) #当有不认识的选项的时候arg为?
    echo "unkonw argument detected"
    exit 1
    ;;
  esac
done

if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
  mkdir -p "$PREFIX_DIR"
  PREFIX_DIR="$(cd "$PREFIX_DIR" && pwd)"
fi

BUILD_LDFLAGS="-Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib:$PREFIX_DIR/lib64:$PREFIX_DIR/lib"
# See https://stackoverflow.com/questions/42344932/how-to-include-correctly-wl-rpath-origin-linker-argument-in-a-makefile
if [[ "owent$LDFLAGS" == "owent" ]]; then
  export LDFLAGS="$BUILD_LDFLAGS"
else
  export LDFLAGS="$LDFLAGS $BUILD_LDFLAGS"
fi
export ORIGIN='$ORIGIN'

# ======================= 转到脚本目录 =======================
WORKING_DIR="$PWD"
if [[ -z "$CC" ]]; then
  export CC=gcc
  export CXX=g++
fi

TEST_SYSTEM_LIBRARIES=(rt pthread dl m)
for TEST_LIB in ${TEST_SYSTEM_LIBRARIES[@]}; do
  echo "#include <cstdio>
int main() { return 0; }" | "$CXX" -o /dev/null -x c++ -l$TEST_LIB -pipe -
  if [[ $? -eq 0 ]]; then
    LDFLAGS="$LDFLAGS -l$TEST_LIB"
  fi
done
export LDFLAGS="$LDFLAGS"

PREFIX_BASE_NAME="$(basename "$PREFIX_DIR")"
BUILD_STAGE1_LIBRARY_PREFIX="$WORKING_DIR/stage1-$PREFIX_BASE_NAME-library"
BUILD_STAGE1_TOOLS_PREFIX="$WORKING_DIR/stage1-$PREFIX_BASE_NAME-tools"
BUILD_STAGE1_GCC_PREFIX="$WORKING_DIR/stage1-$PREFIX_BASE_NAME-gcc"

# ======================= 如果是64位系统且没安装32位的开发包，则编译要gcc加上 --disable-multilib 参数, 不生成32位库 =======================
SYS_LONG_BIT=$(getconf LONG_BIT)
GCC_OPT_DISABLE_MULTILIB=""
if [[ $SYS_LONG_BIT == "64" ]]; then
  GCC_OPT_DISABLE_MULTILIB="--disable-multilib"
  echo "int main() { return 0; }" >conftest.c
  $CC -m32 -o conftest ${CFLAGS} ${CPPFLAGS} ${LDFLAGS} conftest.c >/dev/null 2>&1
  if test $? = 0; then
    echo -e "\\033[32;1mnotice: check 32 bit build test success, multilib enabled.\\033[39;49;0m"
    GCC_OPT_DISABLE_MULTILIB="--enable-multilib"
    rm -f conftest
  else
    echo -e "\\033[32;1mwarning: check 32 bit build test failed, --disable-multilib is added when build gcc.\\033[39;49;0m"
    let CHECK_INFO_SLEEP=$CHECK_INFO_SLEEP+1
  fi
  rm -f conftest.c
fi

# ======================= 如果强制开启，则开启 =======================
if [[ ! -z "$GCC_OPT_DISABLE_MULTILIB" ]] && [[ "$GCC_OPT_DISABLE_MULTILIB"=="--disable-multilib" ]]; then
  for opt in $BUILD_TARGET_CONF_OPTION; do
    if [[ "$opt" == "--enable-multilib" ]]; then
      echo -e "\\033[32;1mwarning: 32 bit build test failed, but --enable-multilib enabled in GCC_OPT_DISABLE_MULTILIB.\\033[39;49;0m"
      GCC_OPT_DISABLE_MULTILIB=""
      break
    fi
    echo $f
  done
fi

# ======================= 并发数: 不超过CPU核心数, 也不超过可用内存能支撑的作业数 =======================
# 最吃内存的是编译 gcc 本身的阶段: x86_64 上实测 31 个作业时峰值约 20GB(平均每个作业 640MB)，其他组件大多只占几百 MB。
# 多数机器上是 CPU 核心数先到上限；内存小的机器(或者还跑着别的程序)上则由可用内存决定，避免把 swap 用满。
#   GCC_PARALLEL_JOB_MEMORY_MB        每个编译作业按多少内存估算(默认768)，设为 0 则不按内存限制
#   GCC_PARALLEL_RESERVED_MEMORY_MB   留给系统和其他程序的内存(默认2048)
#   GCC_PARALLEL_BUILD_MAX_JOBS       并发数的上限
BUILD_CPU_NUMBER=$(nproc)
BUILD_MEMORY_AVAILABLE_KB=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
BUILD_JOBS_MAX_NUMBER=$BUILD_CPU_NUMBER
if [[ $BUILD_JOBS_MAX_NUMBER -gt 6 ]]; then
  BUILD_JOBS_MAX_NUMBER=$(($BUILD_JOBS_MAX_NUMBER - 1))
fi
if [[ "x$GCC_PARALLEL_JOB_MEMORY_MB" == "x" ]]; then
  GCC_PARALLEL_JOB_MEMORY_MB=768
fi
if [[ "x$GCC_PARALLEL_RESERVED_MEMORY_MB" == "x" ]]; then
  GCC_PARALLEL_RESERVED_MEMORY_MB=2048
fi
if [[ $GCC_PARALLEL_JOB_MEMORY_MB -gt 0 && "x$BUILD_MEMORY_AVAILABLE_KB" != "x" ]]; then
  let BUILD_JOBS_BY_MEMORY=($BUILD_MEMORY_AVAILABLE_KB-$GCC_PARALLEL_RESERVED_MEMORY_MB*1024)/$GCC_PARALLEL_JOB_MEMORY_MB/1024
  if [[ $BUILD_JOBS_BY_MEMORY -lt 1 ]]; then
    BUILD_JOBS_BY_MEMORY=1
  fi
  if [[ $BUILD_JOBS_MAX_NUMBER -gt $BUILD_JOBS_BY_MEMORY ]]; then
    BUILD_JOBS_MAX_NUMBER=$BUILD_JOBS_BY_MEMORY
  fi
fi
if [[ "x$GCC_PARALLEL_BUILD_MAX_JOBS" != "x" ]]; then
  if [[ $BUILD_JOBS_MAX_NUMBER -gt $GCC_PARALLEL_BUILD_MAX_JOBS ]]; then
    BUILD_JOBS_MAX_NUMBER=$GCC_PARALLEL_BUILD_MAX_JOBS
  fi
fi

BUILD_THREAD_OPT="-j$BUILD_JOBS_MAX_NUMBER"
# BUILD_THREAD_OPT="";
echo -e "\\033[32;1mnotice: $BUILD_CPU_NUMBER cpu(s), $(($BUILD_MEMORY_AVAILABLE_KB / 1024)) MB memory available. use $BUILD_THREAD_OPT for multi-process compile.\\033[39;49;0m"

# ======================= 统一的包检查和下载函数 =======================
function check_and_download() {
  PKG_NAME="$1"
  PKG_MATCH_EXPR="$2"
  PKG_URL="$3"

  PKG_VAR_VAL=($(find . -maxdepth 1 -type f -name "$PKG_MATCH_EXPR"))
  # Some hosts answer a request with a short html error page instead of the file, so an existing archive is only used
  # when it can be read as a compressed archive. A broken one is removed and downloaded again.
  # (Messages go to stderr: the caller reads the path of the package from stdout.)
  for PKG_VAR_ONE in ${PKG_VAR_VAL[@]}; do
    if ! tar -taf "$PKG_VAR_ONE" > /dev/null 2>&1; then
      echo -e "\\033[33;1m$PKG_VAR_ONE is not a valid archive, it will be downloaded again.\\033[39;49;0m" >&2
      rm -f "$PKG_VAR_ONE" || true
    fi
  done
  PKG_VAR_VAL=($(find . -maxdepth 1 -type f -name "$PKG_MATCH_EXPR"))
  if [[ ${#PKG_VAR_VAL} -gt 0 ]]; then
    echo "${PKG_VAR_VAL[0]}"
    return 0
  fi

  if [[ -z "$PKG_URL" ]]; then
    echo -e "\\033[31;1m$PKG_NAME not found.\\033[39;49;0m"
    return 1
  fi

  if [[ -z "$4" ]]; then
    OUTPUT_FILE="$(basename "$PKG_URL")"
  else
    OUTPUT_FILE="$4"
  fi

  DOWNLOAD_SUCCESS=1
  for ((i = 0; i < 5; ++i)); do
    if [[ $DOWNLOAD_SUCCESS -eq 0 ]]; then
      break
    fi
    DOWNLOAD_SUCCESS=0
    if [[ $i -ne 0 ]]; then
      echo "Retry to download from $PKG_URL to $OUTPUT_FILE again."
      sleep $i || true
    fi
    curl -kL "$PKG_URL" -o "$OUTPUT_FILE" || DOWNLOAD_SUCCESS=1
  done

  if [[ $DOWNLOAD_SUCCESS -ne 0 ]]; then
    echo -e "\\033[31;1mDownload $PKG_NAME from $PKG_URL failed.\\033[39;49;0m"
    rm -f "$OUTPUT_FILE" || true
    return $DOWNLOAD_SUCCESS
  fi

  PKG_VAR_VAL=($(find . -maxdepth 1 -name "$PKG_MATCH_EXPR"))

  if [[ ${#PKG_VAR_VAL} -eq 0 ]]; then
    echo -e "\\033[31;1m$PKG_NAME not found.\\033[39;49;0m"
    return 1
  fi

  echo "${PKG_VAR_VAL[0]}"
}

# ======================= 列表检查函数 =======================
function is_in_list() {
  ele="$1"
  shift

  for i in $*; do
    if [[ "$ele" == "$i" ]]; then
      echo 0
      exit 0
    fi
  done

  echo 1
  exit 1
}

# ======================= 检查 Python 的常用扩展模块 =======================
# 这些模块依赖的库都是脚本自己编译安装的，缺了哪个就说明 python 没有完整构建(比如对应的库没有被 configure 找到)。
# _tkinter 依赖图形环境的头文件，_uuid 依赖 util-linux 的开发头文件，这两个不要求。
# usage: python_modules_ok <python> <0|1: yaml 模块是否必需>
function python_modules_ok() {
  local M
  local FAILED_MODULES=""
  for M in ssl hashlib sqlite3 bz2 lzma compression.zstd ctypes curses curses.panel readline dbm.gnu zlib pyexpat _elementtree _decimal; do
    env -i PATH=/usr/bin:/bin "$1" -c "import $M" >/dev/null 2>&1 || FAILED_MODULES="$FAILED_MODULES $M"
  done
  if [[ "$2" != "0" ]]; then
    env -i PATH=/usr/bin:/bin "$1" -c "import yaml" >/dev/null 2>&1 || FAILED_MODULES="$FAILED_MODULES yaml"
  fi
  if [[ ! -z "$FAILED_MODULES" ]]; then
    echo -e "\\033[31;1mError: python modules can not be imported:$FAILED_MODULES.\\033[39;49;0m"
    return 1
  fi
  return 0
}

# ======================= 安装 PyYAML =======================
# ensurepip 从 python 3.12 起只带 pip，不再带 setuptools，所以没法用 pip 从源码构建 PyYAML。
# 它的纯 Python 实现(lib/yaml)本身是完整的，libyaml 的 C 加速模块只是可选(构建时还需要 Cython)，
# 这里按纯 Python wheel 的布局装进 site-packages。
# usage: install_pyyaml <python> <pyyaml source dir>
function install_pyyaml() {
  "$1" - "$2/lib/yaml" "$COMPOMENTS_PYYAML_VERSION" <<'PYEOF'
import base64
import csv
import hashlib
import io
import os
import shutil
import sysconfig
import sys

yaml_src, version = sys.argv[1], sys.argv[2]
site_packages = sysconfig.get_paths()["purelib"]
dist_info = os.path.join(site_packages, "PyYAML-%s.dist-info" % version)
shutil.rmtree(os.path.join(site_packages, "yaml"), ignore_errors=True)
shutil.rmtree(dist_info, ignore_errors=True)
shutil.copytree(yaml_src, os.path.join(site_packages, "yaml"))
os.makedirs(dist_info)
with open(os.path.join(dist_info, "METADATA"), "w") as f:
    f.write("Metadata-Version: 2.1\nName: PyYAML\nVersion: %s\nSummary: YAML parser and emitter for Python\n" % version)
with open(os.path.join(dist_info, "WHEEL"), "w") as f:
    f.write("Wheel-Version: 1.0\nGenerator: installer.sh\nRoot-Is-Purelib: true\nTag: py3-none-any\n")
# RECORD lists every installed file with its digest, pip needs it to know what PyYAML consists of.
record = io.StringIO()
writer = csv.writer(record, lineterminator="\n")
for root, _, files in os.walk(os.path.join(site_packages, "yaml")):
    for name in sorted(files):
        path = os.path.join(root, name)
        data = open(path, "rb").read()
        digest = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode()
        writer.writerow([os.path.relpath(path, site_packages), "sha256=" + digest, len(data)])
for name in ("METADATA", "WHEEL"):
    path = os.path.join(dist_info, name)
    writer.writerow([os.path.relpath(path, site_packages), "", ""])
with open(os.path.join(dist_info, "RECORD"), "w") as f:
    record.seek(0)
    shutil.copyfileobj(record, f)
    f.write(os.path.relpath(os.path.join(dist_info, "RECORD"), site_packages) + ",,\n")
print("PyYAML %s installed to %s" % (version, site_packages))
PYEOF
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1minstall PyYAML failed.\\033[39;49;0m"
    exit 1
  fi
}

# ======================================= 搞起 =======================================
echo -e "\\033[31;1mcheck complete.\\033[39;49;0m"

# ======================= 准备环境, 把库和二进制目录导入，否则编译会找不到库或文件 =======================
BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
BUILD_BACKUP_LD_LIBRARY_PATH="$LD_LIBRARY_PATH"

export PATH=$BUILD_STAGE1_GCC_PREFIX/bin:$BUILD_STAGE1_LIBRARY_PREFIX/bin:$BUILD_STAGE1_TOOLS_PREFIX/bin:$PATH
echo -e "\\033[32;1mNotice: reset env PATH=$PATH\\033[39;49;0m"

echo "WORKING_DIR                 = $WORKING_DIR"
echo "BUILD_STAGE1_LIBRARY_PREFIX = $BUILD_STAGE1_LIBRARY_PREFIX"
echo "BUILD_STAGE1_TOOLS_PREFIX   = $BUILD_STAGE1_TOOLS_PREFIX"
echo "BUILD_STAGE1_GCC_PREFIX     = $BUILD_STAGE1_GCC_PREFIX"
echo "PREFIX_DIR                  = $PREFIX_DIR"
echo "PKG_CONFIG_PATH             = $PKG_CONFIG_PATH"
echo "BUILD_TARGET_CONF_OPTION    = $BUILD_TARGET_CONF_OPTION"
echo "BUILD_OTHER_CONF_OPTION     = $BUILD_OTHER_CONF_OPTION"
echo "CHECK_INFO_SLEEP            = $CHECK_INFO_SLEEP"
echo "BUILD_CPU_NUMBER            = $BUILD_CPU_NUMBER"
echo "BUILD_THREAD_OPT            = $BUILD_THREAD_OPT"
echo "GCC_OPT_DISABLE_MULTILIB    = $GCC_OPT_DISABLE_MULTILIB"
echo "SYS_LONG_BIT                = $SYS_LONG_BIT"
echo "CC                          = $CC"
echo "CXX                         = $CXX"

echo -e "\\033[32;1mNotice: now, sleep for $CHECK_INFO_SLEEP seconds.\\033[39;49;0m"
sleep $CHECK_INFO_SLEEP

# ======================= 关闭交换分区，否则就爽死了 =======================
swapoff -a
set -x

function cleanup_configure_cache() {
  if [[ -e "config.status" ]]; then
    make distclean || true
    if [[ $# -gt 0 ]]; then
      find "$1" -name config.cache | xargs -r rm || true
    else
      find . -name config.cache | xargs -r rm || true
    fi
  fi
  if [[ -e "Makefile" ]] || [[ -e "makefile" ]]; then
    make clean || true
  fi
}

# install m4
function build_m4() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS=""
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-fPIC -I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-fPIC -I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  # m4 do not support c23 now
  CC_SUPPORT_C23=1
  echo "int main() { return 0; }" | "$CC" -o /dev/null -x c -std=c23 -pipe - || CC_SUPPORT_C23=0
  if [[ $CC_SUPPORT_C23 -ne 0 ]]; then
    CC_SUPPORT_GNU17=1
    echo "int main() { return 0; }" | "$CC" -o /dev/null -x c -std=gnu17 -pipe - || CC_SUPPORT_GNU17=0
    if [[ $CC_SUPPORT_GNU17 -ne 0 ]]; then
      CFLAGS="$CFLAGS -std=gnu17"
    else
      CFLAGS="$CFLAGS -std=c17"
    fi
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list m4 $BUILD_TARGET_COMPOMENTS) ]]; then
    M4_PKG=$(check_and_download "m4" "m4-*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/m4/m4-${COMPOMENTS_M4_VERSION}.tar.gz")
    if [ $? -ne 0 ]; then
      echo -e "$M4_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $M4_PKG
      M4_DIR=$(ls -d m4-* | grep -v \.tar\.gz)
      cd $M4_DIR
      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        ./configure --prefix=$INSTALL_PREFIX_PATH --enable-c++ $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' || make O='$$$$O'
      make install
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build m4 failed.\\033[39;49;0m"
        # exit 1; # m4 is optional, maybe can use m4 on system
        if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
          echo -e "\\033[31;1mError: build m4 failed, but m4 is optional in stage 1.\\033[39;49;0m"
        else
          exit 1
        fi
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install autoconf
function build_autoconf() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS=""
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-fPIC -I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-fPIC -I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list autoconf $BUILD_TARGET_COMPOMENTS) ]]; then
    AUTOCONF_PKG=$(check_and_download "autoconf" "autoconf-*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/autoconf/autoconf-${COMPOMENTS_AUTOCONF_VERSION}.tar.gz")
    if [ $? -ne 0 ]; then
      echo -e "$AUTOCONF_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $AUTOCONF_PKG
      AUTOCONF_DIR=$(ls -d autoconf-* | grep -v \.tar\.gz)
      cd $AUTOCONF_DIR
      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build autoconf failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install automake
function build_automake() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS=""
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-fPIC -I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-fPIC -I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list automake $BUILD_TARGET_COMPOMENTS) ]]; then
    AUTOMAKE_PKG=$(check_and_download "automake" "automake-${COMPOMENTS_AUTOMAKE_VERSION}*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/automake/automake-${COMPOMENTS_AUTOMAKE_VERSION}.tar.gz")
    if [ $? -ne 0 ]; then
      echo -e "$AUTOMAKE_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $AUTOMAKE_PKG
      AUTOMAKE_DIR=$(ls -d automake-${COMPOMENTS_AUTOMAKE_VERSION}* | grep -v \.tar\.gz)
      cd $AUTOMAKE_DIR
      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build automake failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install libtool
function build_libtool() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--disable-shared --enable-static "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list libtool $BUILD_TARGET_COMPOMENTS) ]]; then
    LIBTOOL_PKG=$(check_and_download "libtool" "libtool-${COMPOMENTS_LIBTOOL_VERSION}*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/libtool/libtool-${COMPOMENTS_LIBTOOL_VERSION}.tar.gz")
    if [ $? -ne 0 ]; then
      echo -e "$LIBTOOL_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $LIBTOOL_PKG
      LIBTOOL_DIR=$(ls -d libtool-${COMPOMENTS_LIBTOOL_VERSION}* | grep -v \.tar\.gz)
      cd $LIBTOOL_DIR
      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        ./configure --prefix=$INSTALL_PREFIX_PATH --with-pic=yes $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build libtool failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install pkgconfig
function build_pkgconfig() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--disable-shared --enable-static "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  # pkg-config do not support c23
  CC_SUPPORT_C23=1
  echo "int main() { return 0; }" | "$CC" -o /dev/null -x c -std=c23 -pipe - || CC_SUPPORT_C23=0
  if [[ $CC_SUPPORT_C23 -ne 0 ]]; then
    CC_SUPPORT_GNU17=1
    echo "int main() { return 0; }" | "$CC" -o /dev/null -x c -std=gnu17 -pipe - || CC_SUPPORT_GNU17=0
    if [[ $CC_SUPPORT_GNU17 -ne 0 ]]; then
      CFLAGS="$CFLAGS -std=gnu17"
    else
      CFLAGS="$CFLAGS -std=c17"
    fi
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list pkgconfig $BUILD_TARGET_COMPOMENTS) ]]; then
    PKGCONFIG_PKG=$(check_and_download "pkgconfig" "pkg-config-${COMPOMENTS_PKGCONFIG_VERSION}*.tar.gz" "https://pkg-config.freedesktop.org/releases/pkg-config-${COMPOMENTS_PKGCONFIG_VERSION}.tar.gz")
    if [ $? -ne 0 ]; then
      echo -e "$PKGCONFIG_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $PKGCONFIG_PKG
      PKGCONFIG_DIR=$(ls -d pkg-config-${COMPOMENTS_PKGCONFIG_VERSION}* | grep -v \.tar\.gz)
      cd $PKGCONFIG_DIR
      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH --with-pic=yes --with-internal-glib --with-libiconv=gnu $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build pkgconfig failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install gmp
function build_gmp() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--disable-shared --enable-static "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list gmp $BUILD_TARGET_COMPOMENTS) ]]; then
    GMP_PKG=$(check_and_download "gmp" "gmp-$COMPOMENTS_GMP_VERSION*.tar.xz" "$REPOSITORY_MIRROR_URL_GNU/gmp/gmp-$COMPOMENTS_GMP_VERSION.tar.xz")
    if [ $? -ne 0 ]; then
      echo -e "$GMP_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $GMP_PKG
      GMP_DIR=$(ls -d gmp-$COMPOMENTS_GMP_VERSION* | grep -v \.tar\.xz)
      cd $GMP_DIR
      cleanup_configure_cache

      env "CXXFLAGS=-fexceptions ${STAGE_CFLAGS}${CXXFLAGS}" \
        CFLAGS="${STAGE_CFLAGS}${CFLAGS}" \
        LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" \
        ./configure --prefix=$INSTALL_PREFIX_PATH --enable-cxx --enable-assert --with-pic=yes \
        $BUILD_OTHER_CONF_OPTION $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build gmp failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install mpfr
function build_mpfr() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--disable-shared --enable-static "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list mpfr $BUILD_TARGET_COMPOMENTS) ]]; then
    MPFR_PKG=$(check_and_download "mpfr" "mpfr-$COMPOMENTS_MPFR_VERSION*.tar.xz" "$REPOSITORY_MIRROR_URL_GNU/mpfr/mpfr-$COMPOMENTS_MPFR_VERSION.tar.xz")
    if [[ $? -ne 0 ]]; then
      echo -e "$MPFR_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $MPFR_PKG
      MPFR_DIR=$(ls -d mpfr-$COMPOMENTS_MPFR_VERSION* | grep -v \.tar\.xz)
      cd $MPFR_DIR
      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH --with-gmp=$INSTALL_PREFIX_PATH --enable-assert --with-pic=yes $BUILD_OTHER_CONF_OPTION $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build mpfr failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install mpc
function build_mpc() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--disable-shared --enable-static "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list mpc $BUILD_TARGET_COMPOMENTS) ]]; then
    # mpc 1.4.1 only provides tar.xz
    MPC_PKG=$(check_and_download "mpc" "mpc-$COMPOMENTS_MPC_VERSION*.tar.xz" "$REPOSITORY_MIRROR_URL_GNU/mpc/mpc-$COMPOMENTS_MPC_VERSION.tar.xz")
    if [[ $? -ne 0 ]]; then
      echo -e "$MPC_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $MPC_PKG
      MPC_DIR=$(ls -d mpc-$COMPOMENTS_MPC_VERSION* | grep -v \.tar\.xz)
      cd $MPC_DIR
      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH --with-gmp=$INSTALL_PREFIX_PATH --with-mpfr=$INSTALL_PREFIX_PATH --with-pic=yes \
        $BUILD_OTHER_CONF_OPTION $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build mpc failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install isl
function build_isl() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--disable-shared --enable-static "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list isl $BUILD_TARGET_COMPOMENTS) ]]; then
    ISL_PKG=$(check_and_download "isl" "isl-*$COMPOMENTS_ISL_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/Meinersbur/isl/archive/refs/tags/isl-$COMPOMENTS_ISL_VERSION.tar.gz" "isl-$COMPOMENTS_ISL_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$ISL_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $ISL_PKG
      ISL_DIR=$(ls -d isl-*$COMPOMENTS_ISL_VERSION* | grep -v \.tar\.gz)
      cd $ISL_DIR
      cleanup_configure_cache

      autoreconf -i
      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH --with-gmp-prefix=$INSTALL_PREFIX_PATH --with-pic=yes $BUILD_OTHER_CONF_OPTION $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build isl failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install libatomic_ops
function build_libatomic_ops() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--disable-shared --enable-static "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [ -z "$BUILD_TARGET_COMPOMENTS" ] || [ "0" == $(is_in_list libatomic_ops $BUILD_TARGET_COMPOMENTS) ]; then
    LIBATOMIC_OPS_PKG=$(check_and_download "libatomic_ops" "libatomic_ops-$COMPOMENTS_LIBATOMIC_OPS_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/bdwgc/libatomic_ops/releases/download/v$COMPOMENTS_LIBATOMIC_OPS_VERSION/libatomic_ops-$COMPOMENTS_LIBATOMIC_OPS_VERSION.tar.gz" "libatomic_ops-$COMPOMENTS_LIBATOMIC_OPS_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$LIBATOMIC_OPS_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $LIBATOMIC_OPS_PKG
      LIBATOMIC_OPS_DIR=$(ls -d libatomic_ops-$COMPOMENTS_LIBATOMIC_OPS_VERSION* | grep -v \.tar\.gz)
      # cd $LIBATOMIC_OPS_DIR;
      # cleanup_configure_cache
      #
      # bash ./autogen.sh ;
      # env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
      #  --prefix=$INSTALL_PREFIX_PATH LDFLAGS="${LDFLAGS//\$/\$\$}" --with-pic=yes $STAGE_CONFIGURE_OPTIONS ;
      # make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O';
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build libatomic_ops failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install bdw-gc
function build_bdw_gc() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--enable-shared=no --enable-static=yes "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS_M64="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
    STAGE_LDFLAGS_M32="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="--enable-shared=yes --enable-static=yes"
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS_M64="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
    STAGE_LDFLAGS_M32="-L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS_M64="$STAGE_LDFLAGS_M64 -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"
  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS_M32="$STAGE_LDFLAGS_M32 -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list bdw-gc $BUILD_TARGET_COMPOMENTS) ]]; then
    BDWGC_PKG=$(check_and_download "bdw-gc" "gc-$COMPOMENTS_BDWGC_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/ivmai/bdwgc/releases/download/v$COMPOMENTS_BDWGC_VERSION/gc-$COMPOMENTS_BDWGC_VERSION.tar.gz" "gc-$COMPOMENTS_BDWGC_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$BDWGC_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $BDWGC_PKG
      BDWGC_DIR=$(ls -d gc-$COMPOMENTS_BDWGC_VERSION* | grep -v \.tar\.gz)
      LIBATOMIC_OPS_DIR=$(ls -d libatomic_ops-$COMPOMENTS_LIBATOMIC_OPS_VERSION* | grep -v \.tar\.gz)

      cd $BDWGC_DIR
      if [[ ! -z "$LIBATOMIC_OPS_DIR" ]]; then
        if [[ -e libatomic_ops ]]; then
          rm -rf libatomic_ops
        fi
        mv -f ../$LIBATOMIC_OPS_DIR libatomic_ops
        $(cd libatomic_ops && bash ./autogen.sh)
        autoreconf -i
        BDWGC_LIBATOMIC_OPS=no
      else
        BDWGC_LIBATOMIC_OPS=check
      fi

      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS_M64}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH/multilib/$SYS_LONG_BIT --enable-cplusplus --with-pic=yes --with-libatomic-ops=$BDWGC_LIBATOMIC_OPS \
        $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build bdw-gc failed.\\033[39;49;0m"
        exit 1
      fi

      if [[ $SYS_LONG_BIT == "64" ]] && [[ "$GCC_OPT_DISABLE_MULTILIB" == "--enable-multilib" ]]; then
        cleanup_configure_cache

        env "CFLAGS=-m32 ${STAGE_CFLAGS}${CFLAGS}" "CXXFLAGS=-m32 ${STAGE_CFLAGS}${CXXFLAGS}" LDFLAGS="${STAGE_LDFLAGS_M32}${LDFLAGS//\$/\$\$}" ./configure \
          --prefix=$INSTALL_PREFIX_PATH/multilib/32 --enable-cplusplus --with-pic=yes --with-libatomic-ops=$BDWGC_LIBATOMIC_OPS \
          $STAGE_CONFIGURE_OPTIONS

        make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
        if [[ $? -ne 0 ]]; then
          echo -e "\\033[31;1mError: build bdw-gc with -m32 failed.\\033[39;49;0m"
          exit 1
        fi
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install zlib
function build_zlib() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="-DBUILD_SHARED_LIBS=OFF "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="-DBUILD_SHARED_LIBS=ON "
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list zlib $BUILD_TARGET_COMPOMENTS) ]]; then
    ZLIB_PKG=$(check_and_download "zlib" "zlib-$COMPOMENTS_ZLIB_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/madler/zlib/archive/refs/tags/v$COMPOMENTS_ZLIB_VERSION.tar.gz" "zlib-$COMPOMENTS_ZLIB_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$ZLIB_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $ZLIB_PKG
      ZLIB_DIR=$(ls -d zlib-*$COMPOMENTS_ZLIB_VERSION* | grep -v \.tar\.gz)
      cd "$ZLIB_DIR"
      mkdir -p build_jobs_dir
      cd build_jobs_dir

      if [[ -e CMakeCache.txt ]]; then
        cmake --build . --target clean
        rm -f CMakeCache.txt
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake .. "-DCMAKE_POSITION_INDEPENDENT_CODE=ON" "-DBUILD_TESTING=OFF" "-DCMAKE_INSTALL_PREFIX=$INSTALL_PREFIX_PATH" \
        "-DCMAKE_FIND_ROOT_PATH=$INSTALL_PREFIX_PATH" "-DCMAKE_PREFIX_PATH=$INSTALL_PREFIX_PATH" $STAGE_CONFIGURE_OPTIONS
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: configure zlib failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake --build . $BUILD_THREAD_OPT
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build zlib failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake --install . --prefix "$INSTALL_PREFIX_PATH"

      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: install zlib failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# install xz utils
function build_xz() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CONFIGURE_OPTIONS=""
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--disable-shared "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="--disable-static "
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list xz $BUILD_TARGET_COMPOMENTS) ]]; then
    XZ_PKG=$(check_and_download "xz" "xz-$COMPOMENTS_XZ_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/tukaani-project/xz/releases/download/v$COMPOMENTS_XZ_VERSION/xz-$COMPOMENTS_XZ_VERSION.tar.gz" "xz-$COMPOMENTS_XZ_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$XZ_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $XZ_PKG
      XZ_DIR=$(ls -d xz-$COMPOMENTS_XZ_VERSION* | grep -v \.tar\.gz)
      cd $XZ_DIR

      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH --with-pic=yes $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build xz failed.\\033[39;49;0m"
        exit 1
      fi

      cd "$WORKING_DIR"
    fi
  fi
}

# install zstd
function build_zstd() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="-DBUILD_SHARED_LIBS=OFF "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="-DBUILD_SHARED_LIBS=ON "
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list zstd $BUILD_TARGET_COMPOMENTS) ]]; then
    ZSTD_PKG=$(check_and_download "zstd" "zstd-$COMPOMENTS_ZSTD_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/facebook/zstd/releases/download/v$COMPOMENTS_ZSTD_VERSION/zstd-$COMPOMENTS_ZSTD_VERSION.tar.gz" "zstd-$COMPOMENTS_ZSTD_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$ZSTD_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $ZSTD_PKG
      ZSTD_DIR=$(ls -d zstd-$COMPOMENTS_ZSTD_VERSION* | grep -v \.tar\.gz)
      cd $ZSTD_DIR
      mkdir -p build_jobs_dir
      cd build_jobs_dir

      if [[ -e CMakeCache.txt ]]; then
        cmake --build . --target clean
        rm -f CMakeCache.txt
      fi

      # Using -DCMAKE_INSTALL_LIBDIR=lib to keep the same output directory as configure settings
      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake ../build/cmake "-DCMAKE_POSITION_INDEPENDENT_CODE=ON" "-DZSTD_BUILD_TESTS=OFF" "-DZSTD_BUILD_CONTRIB=0" "-DCMAKE_INSTALL_PREFIX=$INSTALL_PREFIX_PATH" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        "-DCMAKE_FIND_ROOT_PATH=$INSTALL_PREFIX_PATH" "-DCMAKE_PREFIX_PATH=$INSTALL_PREFIX_PATH" $STAGE_CONFIGURE_OPTIONS
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: configure zstd failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake --build . $BUILD_THREAD_OPT
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build zstd failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake --install . --prefix "$INSTALL_PREFIX_PATH"

      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: install zstd failed.\\033[39;49;0m"
        exit 1
      fi

      cd "$WORKING_DIR"
    fi
  fi
}

# install lz4
function build_lz4() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="-DBUILD_SHARED_LIBS=OFF "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="-DBUILD_SHARED_LIBS=ON "
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list lz4 $BUILD_TARGET_COMPOMENTS) ]]; then
    LZ4_PKG=$(check_and_download "lz4" "lz4-$COMPOMENTS_LZ4_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/lz4/lz4/archive/v$COMPOMENTS_LZ4_VERSION.tar.gz" "lz4-$COMPOMENTS_LZ4_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$LZ4_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $LZ4_PKG
      LZ4_DIR=$(ls -d lz4-$COMPOMENTS_LZ4_VERSION* | grep -v \.tar\.gz)
      cd $LZ4_DIR
      mkdir -p build_jobs_dir
      cd build_jobs_dir

      if [[ -e CMakeCache.txt ]]; then
        cmake --build . --target clean
        rm -f CMakeCache.txt
      fi

      # Using -DCMAKE_INSTALL_LIBDIR=lib to keep the same output directory as configure settings
      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake ../build/cmake "-DCMAKE_POSITION_INDEPENDENT_CODE=ON" "-DLZ4_POSITION_INDEPENDENT_LIB=ON" "-DLZ4_BUILD_CLI=ON" "-DLZ4_BUILD_LEGACY_LZ4C=ON" \
        "-DCMAKE_INSTALL_PREFIX=$INSTALL_PREFIX_PATH" "-DCMAKE_FIND_ROOT_PATH=$INSTALL_PREFIX_PATH" "-DCMAKE_PREFIX_PATH=$INSTALL_PREFIX_PATH" \
        -DCMAKE_INSTALL_LIBDIR=lib $STAGE_CONFIGURE_OPTIONS
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: configure lz4 failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake --build . $BUILD_THREAD_OPT
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build lz4 failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake --install . --prefix "$INSTALL_PREFIX_PATH"

      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: install lz4 failed.\\033[39;49;0m"
        exit 1
      fi

      cd "$WORKING_DIR"
    fi
  fi
}

# install libiconv
function build_libiconv() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--enable-static --disable-shared "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="--enable-static --enable-shared "
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list libiconv $BUILD_TARGET_COMPOMENTS) ]]; then
    LIBICONV_PKG=$(check_and_download "libiconv" "libiconv-$COMPOMENTS_LIBICONV_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/libiconv/libiconv-$COMPOMENTS_LIBICONV_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$LIBICONV_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $LIBICONV_PKG
      LIBICONV=$(ls -d libiconv-$COMPOMENTS_LIBICONV_VERSION* | grep -v \.tar\.gz)
      cd $LIBICONV
      cleanup_configure_cache

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH --with-pic=yes --enable-relocatable $STAGE_CONFIGURE_OPTIONS
      make $BUILD_THREAD_OPT O='$$$$O' && make install O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build libiconv failed.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# binutils 2.39+ requires bison 3.0.4+
function build_bison() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--enable-static --disable-shared "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-fPIC -I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="--enable-static --enable-shared "
    STAGE_CFLAGS="-fPIC -I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list bison $BUILD_TARGET_COMPOMENTS) ]]; then
    BISON_PKG=$(check_and_download "bison" "bison-$COMPOMENTS_BISON_VERSION*.tar.xz" "$REPOSITORY_MIRROR_URL_GNU/bison/bison-$COMPOMENTS_BISON_VERSION.tar.xz")
    if [[ $? -ne 0 ]]; then
      echo -e "$BISON_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      find . -name "bison-$COMPOMENTS_BISON_VERSION*" -type d | xargs -r rm -rf
      tar -axvf $BISON_PKG
      BISON_DIR=$(ls -d bison-$COMPOMENTS_BISON_VERSION* | grep -v \.tar\.xz)
      cd $BISON_DIR
      cleanup_configure_cache
      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure \
        --prefix=$INSTALL_PREFIX_PATH $STAGE_CONFIGURE_OPTIONS
      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make $BUILD_THREAD_OPT O='$$$$O' ||
        env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" make
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: Build bison failed - make.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make install O='$$$$O'

      if [[ $? -ne 0 ]] || [[ ! -e "$INSTALL_PREFIX_PATH/bin/bison" ]]; then
        echo -e "\\033[31;1mError: Build bison failed - install.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# Build new version of binutils to support new version of dwarf
function build_bintuils() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--enable-static --disable-shared "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-fPIC -I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
    COMPOMENTS_USE_VERSION=$COMPOMENTS_BINUTILS_STAGE1_VERSION
  else
    STAGE_CONFIGURE_OPTIONS="--enable-gprofng "
    STAGE_CFLAGS="-fPIC -I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
    COMPOMENTS_USE_VERSION=$COMPOMENTS_BINUTILS_VERSION
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ $# -gt 1 ]]; then
    COMPOMENTS_USE_VERSION=$2
  fi

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list binutils $BUILD_TARGET_COMPOMENTS) ]]; then
    BINUTILS_PKG=$(check_and_download "binutils" "binutils-$COMPOMENTS_USE_VERSION*.tar.xz" "$REPOSITORY_MIRROR_URL_GNU/binutils/binutils-$COMPOMENTS_USE_VERSION.tar.xz")
    if [[ $? -ne 0 ]]; then
      echo -e "$BINUTILS_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      find . -name "binutils-$COMPOMENTS_USE_VERSION*" -type d | xargs -r rm -rf
      tar -axvf $BINUTILS_PKG
      BINUTILS_DIR=$(ls -d binutils-$COMPOMENTS_USE_VERSION* | grep -v \.tar\.xz)
      cd $BINUTILS_DIR
      cleanup_configure_cache

      BUILD_BINUTILS_OPTIONS="$STAGE_CONFIGURE_OPTIONS --with-bugurl=$REPOSITORY_MIRROR_URL_GITHUB/owent-utils/bash-shell/issues"
      # gold is removed from the binutils tarball since 2.47, --enable-gold is ignored when gold is absent.
      # We keep it for older versions and let ld.bfd or mold take the place of ld.gold
      BUILD_BINUTILS_OPTIONS="$BUILD_BINUTILS_OPTIONS --enable-build-with-cxx --enable-gold --enable-ld"
      BUILD_BINUTILS_OPTIONS="$BUILD_BINUTILS_OPTIONS --enable-libada --enable-lto --enable-objc-gc --enable-vtable-verify --enable-plugins --enable-host-pie"
      BUILD_BINUTILS_OPTIONS="$BUILD_BINUTILS_OPTIONS --enable-relro --enable-threads --enable-install-libiberty --disable-werror --enable-rpath"
      if [[ $COMPOMENTS_LIBSSP_ENABLE -ne 0 ]]; then
        BUILD_BINUTILS_OPTIONS="$BUILD_BINUTILS_OPTIONS --enable-libssp"
      fi
      # Patch for binutils 2.39(gprofng's documents have some error when building)
      sed -i.bak 's/[[:space:]]doc$//g' gprofng/Makefile.in

      BINUTILS_LDFLAGS="$LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../../lib64:\$ORIGIN/../../lib"
      if [[ $SYS_LONG_BIT -ne 32 ]] && [[ -e "$INSTALL_PREFIX_PATH/multilib/$SYS_LONG_BIT" ]] && [[ -e "$INSTALL_PREFIX_PATH/multilib/32" ]]; then
        BDWGC_PREBIUILT="--with-target-bdw-gc=$INSTALL_PREFIX_PATH/multilib/$SYS_LONG_BIT,32=$INSTALL_PREFIX_PATH/multilib/32"
      else
        BDWGC_PREBIUILT="--with-target-bdw-gc=$INSTALL_PREFIX_PATH/multilib/$SYS_LONG_BIT"
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${BINUTILS_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure --prefix=$INSTALL_PREFIX_PATH \
        --with-gmp=$INSTALL_PREFIX_PATH --with-mpc=$INSTALL_PREFIX_PATH --with-mpfr=$INSTALL_PREFIX_PATH --with-isl=$INSTALL_PREFIX_PATH $BDWGC_PREBIUILT \
        $BUILD_BINUTILS_OPTIONS $BUILD_TARGET_CONF_OPTION

      env LDFLAGS="${STAGE_LDFLAGS}${BINUTILS_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make $BUILD_THREAD_OPT O='$$$$O' ||
        env LDFLAGS="${STAGE_LDFLAGS}${BINUTILS_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: Build binutils failed - make.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${BINUTILS_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make install O='$$$$O'

      if [[ $? -ne 0 ]] || [[ ! -e "$INSTALL_PREFIX_PATH/bin/ld" ]]; then
        echo -e "\\033[31;1mError: Build binutils failed - install.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

function build_make() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--enable-static --disable-shared "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-fPIC -I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS=""
    STAGE_CFLAGS="-fPIC -I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list make $BUILD_TARGET_COMPOMENTS) ]]; then
    MAKE_PKG=$(check_and_download "make" "make-$COMPOMENTS_MAKE_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/make/make-$COMPOMENTS_MAKE_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$MAKE_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      find . -name "make-$COMPOMENTS_MAKE_VERSION*" -type d | xargs -r rm -rf
      tar -axvf $MAKE_PKG
      MAKE_DIR=$(ls -d make-$COMPOMENTS_MAKE_VERSION* | grep -v \.tar\.gz)
      mkdir -p $MAKE_DIR/build
      cd $MAKE_DIR/build
      cleanup_configure_cache

      MAKE_LDFLAGS="$LDFLAGS -Wl,-rpath=\$ORIGIN/../../lib64:\$ORIGIN/../../lib"

      env LDFLAGS="${STAGE_LDFLAGS}${MAKE_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" ../configure --prefix=$INSTALL_PREFIX_PATH \
        --with-libiconv-prefix=$INSTALL_PREFIX_PATH --with-guile --enable-year2038 \
        $BUILD_TARGET_CONF_OPTION $STAGE_CONFIGURE_OPTIONS

      env LDFLAGS="${STAGE_LDFLAGS}${MAKE_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" make $BUILD_THREAD_OPT O='\$$O' ||
        env LDFLAGS="${STAGE_LDFLAGS}${MAKE_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" make O='\$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: Build make failed - make.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${MAKE_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" make install O='\$$O'

      if [[ $? -ne 0 ]] || [[ ! -e "$INSTALL_PREFIX_PATH/bin/make" ]]; then
        echo -e "\\033[31;1mError: Install make failed - install.\\033[39;49;0m"
        exit 1
      fi
      cd "$WORKING_DIR"
    fi
  fi
}

# ======================= build internal glibc =======================
function build_glibc() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--enable-static --enable-shared "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-fPIC -I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="--enable-static --enable-shared "
    STAGE_CFLAGS="-fPIC -I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"

  GLIBC_PKG=$(check_and_download "glibc" "glibc-$COMPOMENTS_INTERNAL_GLIBC_VERSION*.tar.xz" "$REPOSITORY_MIRROR_URL_GNU/glibc/glibc-$COMPOMENTS_INTERNAL_GLIBC_VERSION.tar.xz")
  if [[ $? -ne 0 ]]; then
    echo -e "$GLIBC_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    find . -name "glibc-$COMPOMENTS_INTERNAL_GLIBC_VERSION*" -type d | xargs -r rm -rf
    tar -axvf $GLIBC_PKG
    GLIBC_DIR=$(ls -d glibc-$COMPOMENTS_INTERNAL_GLIBC_VERSION* | grep -v \.tar\.xz)
    mkdir -p glibc_build_dir
    cd glibc_build_dir
    cleanup_configure_cache

    BUILD_GLIBC_OPTIONS="$STAGE_CONFIGURE_OPTIONS --with-bugurl=$REPOSITORY_MIRROR_URL_GITHUB/owent-utils/bash-shell/issues"

    GLIBC_LDFLAGS="$LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../../lib64:\$ORIGIN/../../lib"

    env LDFLAGS="${STAGE_LDFLAGS}${GLIBC_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" ./configure --prefix=$INSTALL_PREFIX_PATH/internal-runtime \
      $BUILD_GLIBC_OPTIONS $BUILD_TARGET_CONF_OPTION

    env LDFLAGS="${STAGE_LDFLAGS}${GLIBC_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make $BUILD_THREAD_OPT O='$$$$O' ||
      env LDFLAGS="${STAGE_LDFLAGS}${GLIBC_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make O='$$$$O'
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build glibc failed - make.\\033[39;49;0m"
      exit 1
    fi

    env LDFLAGS="${STAGE_LDFLAGS}${GLIBC_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make install $BUILD_THREAD_OPT O='$$$$O' ||
      env LDFLAGS="${STAGE_LDFLAGS}${GLIBC_LDFLAGS//\$/\$\$}" PATH="$INSTALL_PREFIX_PATH/bin:$PATH" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" make install O='$$$$O'
    if [[ $? -ne 0 ]] || [[ ! -e "$INSTALL_PREFIX_PATH/bin/ld" ]]; then
      echo -e "\\033[31;1mError: Install glibc failed - install.\\033[39;49;0m"
      exit 1
    fi
    cd "$WORKING_DIR"
  fi
}

# ======================= build gcc =======================
function build_gcc() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_GCC_VERSION="$2"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""

  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_GCC_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="--enable-shared --enable-static "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-fPIC -B$INSTALL_PREFIX_PATH/bin"
    STAGE_LDFLAGS="-B$BUILD_STAGE1_LIBRARY_PREFIX/bin"
    STAGE_LIBRARY_PREFIX="$BUILD_STAGE1_LIBRARY_PREFIX"
    GCC_CONF_OPTION_LD_RPATH=""
  else
    STAGE_CONFIGURE_OPTIONS="--enable-bootstrap --enable-shared --enable-static"
    STAGE_CFLAGS="-fPIC -B$INSTALL_PREFIX_PATH/bin"
    STAGE_LDFLAGS="-B$INSTALL_PREFIX_PATH/bin"
    STAGE_LIBRARY_PREFIX="$INSTALL_PREFIX_PATH"
    GCC_CONF_OPTION_LD_RPATH="-Wl,-rpath=\$ORIGIN:$INSTALL_PREFIX_PATH/lib64:$INSTALL_PREFIX_PATH/lib:\$ORIGIN/../lib64:\$ORIGIN/../lib:\$ORIGIN/../../../../lib64:\$ORIGIN/../../../../lib"
  fi

  # GCC 16 uses C23 features in its own headers(e.g. bool in gcc/config/i386/i386.h),
  # remove the -std=xxx added by the C23 incompatible components(m4, pkg-config and etc.)
  GCC_CFLAGS="$(echo "$CFLAGS" | sed -E 's/(^|[[:space:]])-std=[[:alnum:]_]+//g')"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list gcc $BUILD_TARGET_COMPOMENTS) ]]; then
    # ======================= gcc包 =======================
    GCC_PKG=$(check_and_download "gcc" "gcc-$STAGE_GCC_VERSION*.tar.xz" "$REPOSITORY_MIRROR_URL_GNU/gcc/gcc-$STAGE_GCC_VERSION/gcc-$STAGE_GCC_VERSION.tar.xz")
    if [[ $? -ne 0 ]]; then
      echo -e "$GCC_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      GCC_DIR=$(ls -d gcc-$STAGE_GCC_VERSION* | grep -v \.tar\.xz)
      if [[ -z "$GCC_DIR" ]]; then
        tar -axvf $GCC_PKG
        GCC_DIR=$(ls -d gcc-$STAGE_GCC_VERSION* | grep -v \.tar\.xz)
      fi
      if [[ -e gcc_build_dir ]]; then
        rm -rf gcc_build_dir
      fi
      mkdir -p gcc_build_dir
      cd gcc_build_dir
      # ======================= 这一行的最后一个参数请注意，如果要支持其他语言要安装依赖库并打开对该语言的支持 =======================
      if [[ $SYS_LONG_BIT -ne 32 ]] && [[ -e "$STAGE_LIBRARY_PREFIX/multilib/$SYS_LONG_BIT" ]] && [[ -e "$STAGE_LIBRARY_PREFIX/multilib/32" ]]; then
        BDWGC_PREBIUILT="--with-target-bdw-gc=$STAGE_LIBRARY_PREFIX/multilib/$SYS_LONG_BIT,32=$STAGE_LIBRARY_PREFIX/multilib/32"
      else
        BDWGC_PREBIUILT="--with-target-bdw-gc=$STAGE_LIBRARY_PREFIX/multilib/$SYS_LONG_BIT"
      fi

      GCC_CONF_OPTION_ALL="--prefix=$INSTALL_PREFIX_PATH"
      BUILD_TARGET_TRIPLE=$(env LANG=en_US.UTF-8 LANGUAGE=en_US.UTF-8 LC_ALL=en_US.UTF-8 "$CC" -v 2>&1 | grep -i 'target:' | awk '{print $NF}')
      if [[ ! -z "$BUILD_TARGET_TRIPLE" ]]; then
        GCC_CONF_OPTION_ALL="$GCC_CONF_OPTION_ALL --build=$BUILD_TARGET_TRIPLE"
      fi
      GCC_CONF_OPTION_ALL="$GCC_CONF_OPTION_ALL --with-gmp=$STAGE_LIBRARY_PREFIX --with-mpc=$STAGE_LIBRARY_PREFIX --with-mpfr=$STAGE_LIBRARY_PREFIX"
      GCC_CONF_OPTION_ALL="$GCC_CONF_OPTION_ALL --with-isl=$STAGE_LIBRARY_PREFIX --with-zstd=$STAGE_LIBRARY_PREFIX --with-libiconv-prefix=$STAGE_LIBRARY_PREFIX $BDWGC_PREBIUILT "
      GCC_CONF_OPTION_ALL="$GCC_CONF_OPTION_ALL --enable-gnu-unique-object --enable-build-with-cxx --disable-libjava-multilib --enable-checking=release"
      GCC_CONF_OPTION_ALL="$GCC_CONF_OPTION_ALL --enable-gold --enable-ld --enable-libada --enable-lto --enable-objc-gc --enable-gprofng --enable-vtable-verify"
      if [[ $COMPOMENTS_LIBSSP_ENABLE -ne 0 ]]; then
        GCC_CONF_OPTION_ALL="$GCC_CONF_OPTION_ALL --enable-libssp"
      fi
      GCC_CONF_OPTION_ALL="$GCC_CONF_OPTION_ALL --enable-linker-build-id --enable-rpath"
      # See https://stackoverflow.com/questions/13334300/how-to-build-and-install-gcc-with-built-in-rpath
      GCC_CONF_LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS//\$/\$\$} ${GCC_CONF_OPTION_LD_RPATH//\$/\$\$}"
      if [[ "x$LD_RUN_PATH" == "x" ]]; then
        GCC_CONF_LD_RUN_PATH="${GCC_CONF_OPTION_LD_RPATH}"
      else
        GCC_CONF_LD_RUN_PATH="$LD_RUN_PATH ${GCC_CONF_OPTION_LD_RPATH}"
      fi
      if [[ ! -z "$GCC_CONF_OPTION_LD_RPATH" ]]; then
        GCC_CONF_OPTION_BOOT_LDFLAGS=("--with-boot-ldflags=${GCC_CONF_OPTION_LD_RPATH//\$/\\\$}")
      else
        GCC_CONF_OPTION_BOOT_LDFLAGS=()
      fi
      GCC_CONF_OPTION_ALL="$GCC_CONF_OPTION_ALL $GCC_OPT_DISABLE_MULTILIB $BUILD_TARGET_CONF_OPTION"
      # env CFLAGS="--ggc-min-expand=0 --ggc-min-heapsize=6291456" CXXFLAGS="--ggc-min-expand=0 --ggc-min-heapsize=6291456" 老版本的gcc没有这个选项
      env LDFLAGS="$GCC_CONF_LDFLAGS" LD_RUN_PATH="$GCC_CONF_LD_RUN_PATH" \
        LDFLAGS_FOR_TARGET="$GCC_CONF_LDFLAGS" LDFLAGS_FOR_BUILD="$GCC_CONF_LDFLAGS" BOOT_LDFLAGS="$GCC_CONF_LDFLAGS" \
        CFLAGS="${STAGE_CFLAGS}${GCC_CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        ../$GCC_DIR/configure \
        --with-pkgversion="OWenT GCC $COMPOMENTS_GCC_VERSION" \
        "${GCC_CONF_OPTION_BOOT_LDFLAGS[@]}" $GCC_CONF_OPTION_ALL $STAGE_CONFIGURE_OPTIONS
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: configure gcc failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="$GCC_CONF_LDFLAGS" LD_RUN_PATH="$GCC_CONF_LD_RUN_PATH" \
        LDFLAGS_FOR_TARGET="$GCC_CONF_LDFLAGS" LDFLAGS_FOR_BUILD="$GCC_CONF_LDFLAGS" BOOT_LDFLAGS="$GCC_CONF_LDFLAGS" \
        CFLAGS="${STAGE_CFLAGS}${GCC_CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        make $BUILD_THREAD_OPT O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build gcc failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="$GCC_CONF_LDFLAGS" LD_RUN_PATH="$GCC_CONF_LD_RUN_PATH" \
        LDFLAGS_FOR_TARGET="$GCC_CONF_LDFLAGS" LDFLAGS_FOR_BUILD="$GCC_CONF_LDFLAGS" BOOT_LDFLAGS="$GCC_CONF_LDFLAGS" \
        CFLAGS="${STAGE_CFLAGS}${GCC_CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        make install O='$$$$O'
      cd "$WORKING_DIR"

      ls $INSTALL_PREFIX_PATH/bin/*gcc
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: install gcc failed.\\033[39;49;0m"
        exit 1
      fi

      # ======================= 建立cc和c++软链接 =======================
      ln -s $INSTALL_PREFIX_PATH/bin/gcc $INSTALL_PREFIX_PATH/bin/cc || true
      ln -s $INSTALL_PREFIX_PATH/bin/g++ $INSTALL_PREFIX_PATH/bin/c++ || true
    fi
  fi
}

# install mold
function build_mold() {
  INSTALL_PREFIX_PATH="$1"
  STAGE_CFLAGS=""
  STAGE_LDFLAGS=""
  if [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_LIBRARY_PREFIX" ]] || [[ "$INSTALL_PREFIX_PATH" == "$BUILD_STAGE1_TOOLS_PREFIX" ]]; then
    STAGE_CONFIGURE_OPTIONS="-DBUILD_SHARED_LIBS=OFF "
    BUILD_BACKUP_PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
    if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig"
    else
      export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
    fi
    STAGE_CFLAGS="-I$BUILD_STAGE1_LIBRARY_PREFIX/include "
    STAGE_LDFLAGS="-L$BUILD_STAGE1_LIBRARY_PREFIX/lib64 -L$BUILD_STAGE1_LIBRARY_PREFIX/lib "
  else
    STAGE_CONFIGURE_OPTIONS="-DBUILD_SHARED_LIBS=ON "
    STAGE_CFLAGS="-I$INSTALL_PREFIX_PATH/include "
    STAGE_LDFLAGS="-L$INSTALL_PREFIX_PATH/lib64 -L$INSTALL_PREFIX_PATH/lib "
  fi

  echo "$LDFLAGS" | grep -F '$ORIGIN/../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib"
  echo "$LDFLAGS" | grep -F '$ORIGIN/../../lib64' || STAGE_LDFLAGS="$STAGE_LDFLAGS -Wl,-rpath=\$ORIGIN/../../lib64:\$ORIGIN/../../lib:\$ORIGIN"

  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list mold $BUILD_TARGET_COMPOMENTS) ]]; then
    MOLD_PKG=$(check_and_download "mold" "mold-$COMPOMENTS_MOLD_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/rui314/mold/archive/refs/tags/v$COMPOMENTS_MOLD_VERSION.tar.gz" "mold-$COMPOMENTS_MOLD_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$MOLD_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf $MOLD_PKG
      MOLD_DIR=$(ls -d mold-$COMPOMENTS_MOLD_VERSION* | grep -v \.tar\.gz)
      mkdir -p "$MOLD_DIR/build_jobs_dir"
      cd "$MOLD_DIR/build_jobs_dir"

      if [[ -e CMakeCache.txt ]]; then
        cmake --build . --target clean
        rm -f CMakeCache.txt
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake .. "-DCMAKE_POSITION_INDEPENDENT_CODE=ON" "-DBUILD_TESTING=OFF" \
        "-DCMAKE_INSTALL_PREFIX=$INSTALL_PREFIX_PATH" \
        "-DCMAKE_FIND_ROOT_PATH=$INSTALL_PREFIX_PATH;$INSTALL_PREFIX_PATH/internal-packages" \
        "-DCMAKE_PREFIX_PATH=$INSTALL_PREFIX_PATH;$INSTALL_PREFIX_PATH/internal-packages" \
        $STAGE_CONFIGURE_OPTIONS
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: configure mold failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake --build . $BUILD_THREAD_OPT
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: build mold failed.\\033[39;49;0m"
        exit 1
      fi

      env LDFLAGS="${STAGE_LDFLAGS}${LDFLAGS}" CFLAGS="${STAGE_CFLAGS}${CFLAGS}" CXXFLAGS="${STAGE_CFLAGS}${CXXFLAGS}" \
        cmake --install . --prefix "$INSTALL_PREFIX_PATH"

      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: install mold failed.\\033[39;49;0m"
        exit 1
      fi

      cd "$WORKING_DIR"
    fi
  fi
}

# Build stage1 libraries and tools
if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
  export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_STAGE1_TOOLS_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_TOOLS_PREFIX/lib/pkgconfig"
else
  export PKG_CONFIG_PATH="$BUILD_STAGE1_LIBRARY_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_LIBRARY_PREFIX/lib/pkgconfig:$BUILD_STAGE1_TOOLS_PREFIX/lib64/pkgconfig:$BUILD_STAGE1_TOOLS_PREFIX/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
fi

# Prepare directories
mkdir -p "$BUILD_STAGE1_LIBRARY_PREFIX/include"
mkdir -p "$BUILD_STAGE1_LIBRARY_PREFIX/lib"
mkdir -p "$BUILD_STAGE1_LIBRARY_PREFIX/lib64"

build_m4 "$BUILD_STAGE1_TOOLS_PREFIX"
build_autoconf "$BUILD_STAGE1_TOOLS_PREFIX"
build_automake "$BUILD_STAGE1_TOOLS_PREFIX"
build_libtool "$BUILD_STAGE1_TOOLS_PREFIX"
build_libiconv "$BUILD_STAGE1_LIBRARY_PREFIX"
build_pkgconfig "$BUILD_STAGE1_TOOLS_PREFIX"
build_gmp "$BUILD_STAGE1_LIBRARY_PREFIX"
build_mpfr "$BUILD_STAGE1_LIBRARY_PREFIX"
build_mpc "$BUILD_STAGE1_LIBRARY_PREFIX"
build_isl "$BUILD_STAGE1_LIBRARY_PREFIX"
build_libatomic_ops "$BUILD_STAGE1_LIBRARY_PREFIX"
build_bdw_gc "$BUILD_STAGE1_LIBRARY_PREFIX"
build_zlib "$BUILD_STAGE1_LIBRARY_PREFIX"
build_xz "$BUILD_STAGE1_LIBRARY_PREFIX"
build_zstd "$BUILD_STAGE1_LIBRARY_PREFIX"
build_lz4 "$BUILD_STAGE1_LIBRARY_PREFIX"
build_bison "$BUILD_STAGE1_LIBRARY_PREFIX"
build_bintuils "$BUILD_STAGE1_TOOLS_PREFIX" "$COMPOMENTS_BINUTILS_STAGE1_VERSION"
build_make "$BUILD_STAGE1_TOOLS_PREFIX"
if [[ "$CC" == "gcc" ]] && [[ $("$CC" -dM -E - </dev/null | grep __GNUC__ | awk '{print $NF}') -lt ${COMPOMENTS_BOOTSTRAP_GCC_VERSION/.*/} ]]; then
  build_gcc "$BUILD_STAGE1_GCC_PREFIX" "$COMPOMENTS_BOOTSTRAP_GCC_VERSION"
else
  build_gcc "$BUILD_STAGE1_GCC_PREFIX" "$COMPOMENTS_GCC_VERSION"
fi

if [[ "x$BUILD_BACKUP_LD_LIBRARY_PATH" == "x" ]]; then
  export LD_LIBRARY_PATH="$PREFIX_DIR/lib64:$PREFIX_DIR/lib:$BUILD_STAGE1_GCC_PREFIX/lib64:$BUILD_STAGE1_GCC_PREFIX/lib"
else
  export LD_LIBRARY_PATH="$PREFIX_DIR/lib64:$PREFIX_DIR/lib:$BUILD_STAGE1_GCC_PREFIX/lib64:$BUILD_STAGE1_GCC_PREFIX/lib:$BUILD_BACKUP_LD_LIBRARY_PATH"
fi
export PATH=$PREFIX_DIR/bin:$PATH

echo -e "\\033[32;1mNotice: reset env LD_LIBRARY_PATH=$LD_LIBRARY_PATH\\033[39;49;0m"
echo -e "\\033[32;1mNotice: reset env PATH=$PATH\\033[39;49;0m"

export CC=$BUILD_STAGE1_GCC_PREFIX/bin/gcc
export CXX=$BUILD_STAGE1_GCC_PREFIX/bin/g++
if [[ "x$BUILD_BACKUP_PKG_CONFIG_PATH" == "x" ]]; then
  export PKG_CONFIG_PATH="$PREFIX_DIR/lib64/pkgconfig:$PREFIX_DIR/lib/pkgconfig:$PREFIX_DIR/internal-packages/lib/pkgconfig"
else
  export PKG_CONFIG_PATH="$PREFIX_DIR/lib64/pkgconfig:$PREFIX_DIR/lib/pkgconfig:$PREFIX_DIR/internal-packages/lib/pkgconfig:$BUILD_BACKUP_PKG_CONFIG_PATH"
fi
for ADDITIONAL_PKGCONFIG_PATH in $(find $PREFIX_DIR -name pkgconfig); do
  export PKG_CONFIG_PATH="$ADDITIONAL_PKGCONFIG_PATH:$PKG_CONFIG_PATH"
done

if [[ -z "$CFLAGS" ]]; then
  export CFLAGS="-fPIC -I$PREFIX_DIR/include"
else
  export CFLAGS="$CFLAGS -fPIC -I$PREFIX_DIR/include"
fi
if [[ -z "$CXXFLAGS" ]]; then
  export CXXFLAGS="-fPIC -I$PREFIX_DIR/include"
else
  export CXXFLAGS="$CXXFLAGS -fPIC -I$PREFIX_DIR/include"
fi
if [[ -z "$LDFLAGS" ]]; then
  export LDFLAGS="-L$PREFIX_DIR/lib64 -L$PREFIX_DIR/lib"
else
  export LDFLAGS="-L$PREFIX_DIR/lib64 -L$PREFIX_DIR/lib $LDFLAGS"
fi

# bootstrap
mkdir -p "$PREFIX_DIR/include"
mkdir -p "$PREFIX_DIR/lib"
mkdir -p "$PREFIX_DIR/lib64"

build_m4 "$PREFIX_DIR"
build_autoconf "$PREFIX_DIR"
build_automake "$PREFIX_DIR"
build_libtool "$PREFIX_DIR"
build_libiconv "$PREFIX_DIR"
build_mold "$PREFIX_DIR"

# Switch linker to mold
LDFLAGS_WITH_DEFAULT_LINKER="$LDFLAGS -B$PREFIX_DIR/bin"
if [[ -e "$PREFIX_DIR/libexec/mold/ld" ]]; then
  export LDFLAGS="$LDFLAGS -fuse-ld=mold -B$PREFIX_DIR/libexec/mold -B$PREFIX_DIR/bin"
else
  export LDFLAGS="$LDFLAGS -fuse-ld=mold -B$PREFIX_DIR/bin"
fi

build_pkgconfig "$PREFIX_DIR"
build_gmp "$PREFIX_DIR"
build_mpfr "$PREFIX_DIR"
build_mpc "$PREFIX_DIR"
build_isl "$PREFIX_DIR"
build_libatomic_ops "$PREFIX_DIR"
build_bdw_gc "$PREFIX_DIR"
build_zlib "$PREFIX_DIR"
build_xz "$PREFIX_DIR"
build_zstd "$PREFIX_DIR"
build_lz4 "$PREFIX_DIR"
build_make "$PREFIX_DIR"
build_bison "$PREFIX_DIR"
build_bintuils "$PREFIX_DIR"
build_gcc "$PREFIX_DIR" "$COMPOMENTS_GCC_VERSION"

if [[ "x$BUILD_BACKUP_LD_LIBRARY_PATH" == "x" ]]; then
  export LD_LIBRARY_PATH="$PREFIX_DIR/lib64:$PREFIX_DIR/lib"
else
  export LD_LIBRARY_PATH="$PREFIX_DIR/lib64:$PREFIX_DIR/lib:$BUILD_BACKUP_LD_LIBRARY_PATH"
fi
export CC=$PREFIX_DIR/bin/gcc
export CXX=$PREFIX_DIR/bin/g++

# ======================= install openssl [后面有些组件依赖] =======================
# openssl的依赖太广泛了，所以不放进默认的查找目录，以防外部使用者会使用到这里的版本。如果需要使用，可以手动导入这里的openssl
if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list openssl $BUILD_TARGET_COMPOMENTS) ]]; then
  # OPENSSL_PKG=$(check_and_download "openssl" "openssl-$COMPOMENTS_OPENSSL_VERSION*.tar.gz" "https://www.openssl.org/source/openssl-$COMPOMENTS_OPENSSL_VERSION.tar.gz")
  # OPENSSL_PKG=$(check_and_download "openssl" "openssl-$COMPOMENTS_OPENSSL_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/quictls/openssl/archive/refs/tags/openssl-$COMPOMENTS_OPENSSL_VERSION-quic1.tar.gz" "openssl-$COMPOMENTS_OPENSSL_VERSION-quic1.tar.gz")
  OPENSSL_PKG=$(check_and_download "openssl" "openssl-$COMPOMENTS_OPENSSL_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/openssl/openssl/releases/download/openssl-$COMPOMENTS_OPENSSL_VERSION/openssl-$COMPOMENTS_OPENSSL_VERSION.tar.gz" "openssl-$COMPOMENTS_OPENSSL_VERSION.tar.gz")
  if [[ $? -ne 0 ]]; then
    echo -e "$OPENSSL_PKG"
    exit 1
  fi
  mkdir -p $PREFIX_DIR/internal-packages
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf $OPENSSL_PKG
    OPENSSL_SRC_DIR=$(ls -d openssl-*$COMPOMENTS_OPENSSL_VERSION* | grep -v \.tar\.gz)
    cd $OPENSSL_SRC_DIR
    cleanup_configure_cache
    # @see https://wiki.openssl.org/index.php/Compilation_and_Installation
    # "enable-static-engine" is removed, it's a no-op since openssl 1.1.0 and openssl 4.x rejects it
    env LDFLAGS="${LDFLAGS//\$/\$\$}" ./config "--prefix=$PREFIX_DIR/internal-packages" "--openssldir=$PREFIX_DIR/internal-packages/ssl" "--release" \
      "no-dso" "no-tests" "no-external-tests" "no-idea" "no-md4" "no-mdc2" "no-rc2" \
      "no-ssl3" "no-weak-ssl-ciphers" "enable-ec_nistp_64_gcc_128" "-fpic" "shared" # "--api=1.1.1"
    make $BUILD_THREAD_OPT || make
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: build openssl failed.\\033[39;49;0m"
      exit 1
    fi
    make install_sw install_ssldirs
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: install openssl failed.\\033[39;49;0m"
      exit 1
    fi
    if [[ $? -eq 0 ]]; then
      OPENSSL_INSTALL_DIR=$PREFIX_DIR/internal-packages
      mkdir -p "$OPENSSL_INSTALL_DIR/ssl"
      for COPY_SSL_DIR in "/etc/pki/tls/" "/usr/lib/ssl" "/etc/ssl/"; do
        if [[ -e "$COPY_SSL_DIR/cert.pem" ]]; then
          rsync -rL "$COPY_SSL_DIR/cert.pem" "$OPENSSL_INSTALL_DIR/ssl/"
        fi

        if [[ -e "$COPY_SSL_DIR/certs" ]]; then
          mkdir -p "$OPENSSL_INSTALL_DIR/ssl/certs/"
          rsync -rL "$COPY_SSL_DIR/certs/"* "$OPENSSL_INSTALL_DIR/ssl/certs/"
        fi
      done

      # Some build system use <PREFIX>/lib to link openssl, but openssl 3.0 install files to <PREFIX>/lib64
      # We need patch these files to support legacy tools(Such as cmake and Python)
      if [[ -e "$PREFIX_DIR/internal-packages/lib64" ]]; then
        mkdir -p "$PREFIX_DIR/internal-packages/lib/pkgconfig"
        if [[ -e "$PREFIX_DIR/internal-packages/lib64/ossl-modules" ]] && [[ ! -e "$PREFIX_DIR/internal-packages/lib/ossl-modules" ]]; then
          ln -s "$PREFIX_DIR/internal-packages/lib64/ossl-modules" "$PREFIX_DIR/internal-packages/lib/ossl-modules"
        fi
        for OPENSSL_ALIAS_PATH in "$PREFIX_DIR/internal-packages/lib64/engines-"*; do
          OPENSSL_ALIAS_BASENAME="$(basename "$OPENSSL_ALIAS_PATH")"
          if [[ -e "$PREFIX_DIR/internal-packages/lib64/$OPENSSL_ALIAS_BASENAME" ]] && [[ ! -e "$PREFIX_DIR/internal-packages/lib/$OPENSSL_ALIAS_BASENAME" ]]; then
            ln -s "$PREFIX_DIR/internal-packages/lib64/$OPENSSL_ALIAS_BASENAME" "$PREFIX_DIR/internal-packages/lib/$OPENSSL_ALIAS_BASENAME"
          fi
        done
        for OPENSSL_ALIAS_PATH in "$PREFIX_DIR/internal-packages/lib64/"*crypto.* \
          "$PREFIX_DIR/internal-packages/lib64/"*ssl.* \
          "$PREFIX_DIR/internal-packages/lib64/"*openssl.*; do
          OPENSSL_ALIAS_BASENAME="$(basename "$OPENSSL_ALIAS_PATH")"
          if [[ -e "$PREFIX_DIR/internal-packages/lib64/$OPENSSL_ALIAS_BASENAME" ]] && [[ ! -e "$PREFIX_DIR/internal-packages/lib/$OPENSSL_ALIAS_BASENAME" ]]; then
            ln "$PREFIX_DIR/internal-packages/lib64/$OPENSSL_ALIAS_BASENAME" "$PREFIX_DIR/internal-packages/lib/$OPENSSL_ALIAS_BASENAME"
          fi
        done
        for OPENSSL_ALIAS_PATH in "$PREFIX_DIR/internal-packages/lib64/pkgconfig/"*crypto.* \
          "$PREFIX_DIR/internal-packages/lib64/pkgconfig/"*ssl.* \
          "$PREFIX_DIR/internal-packages/lib64/pkgconfig/"*openssl.*; do
          OPENSSL_ALIAS_BASENAME="$(basename "$OPENSSL_ALIAS_PATH")"
          if [[ -e "$PREFIX_DIR/internal-packages/lib64/pkgconfig/$OPENSSL_ALIAS_BASENAME" ]] && [[ ! -e "$PREFIX_DIR/internal-packages/lib/pkgconfig/$OPENSSL_ALIAS_BASENAME" ]]; then
            ln "$PREFIX_DIR/internal-packages/lib64/pkgconfig/$OPENSSL_ALIAS_BASENAME" "$PREFIX_DIR/internal-packages/lib/pkgconfig/$OPENSSL_ALIAS_BASENAME"
          fi
        done
      fi
    fi
    cd "$WORKING_DIR"
  fi
fi

# Add rpath of internal-packages
export LDFLAGS="$LDFLAGS -Wl,-rpath=\$ORIGIN/../internal-packages/lib64:\$ORIGIN/../internal-packages/lib:$PREFIX_DIR/internal-packages/lib64:$PREFIX_DIR/internal-packages/lib"
export LDFLAGS_WITH_DEFAULT_LINKER="$LDFLAGS_WITH_DEFAULT_LINKER -Wl,-rpath=\$ORIGIN/../internal-packages/lib64:\$ORIGIN/../internal-packages/lib:$PREFIX_DIR/internal-packages/lib64:$PREFIX_DIR/internal-packages/lib"

# ======================= install libffi [后面有些组件依赖] =======================
if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list libffi $BUILD_TARGET_COMPOMENTS) ]]; then
  LIBFFI_PKG=$(check_and_download "libffi" "libffi-$COMPOMENTS_LIBFFI_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/libffi/libffi/releases/download/v$COMPOMENTS_LIBFFI_VERSION/libffi-$COMPOMENTS_LIBFFI_VERSION.tar.gz")
  if [[ $? -ne 0 ]]; then
    echo -e "$LIBFFI_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf $LIBFFI_PKG
    LIBFFI_DIR=$(ls -d libffi-$COMPOMENTS_LIBFFI_VERSION* | grep -v \.tar\.gz)
    cd "$LIBFFI_DIR"
    cleanup_configure_cache

    env LDFLAGS="${LDFLAGS//\$/\$\$}" ./configure --prefix=$PREFIX_DIR --with-pic=yes
    make $BUILD_THREAD_OPT || make
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build libffi failed.\\033[39;49;0m"
      exit 1
    fi
    make install
    cd "$WORKING_DIR"
  fi
fi

# ======================= install ncurses =======================
function build_ncurses() {
  INSTALL_PREFIX_PATH="$1"
  if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list ncurses $BUILD_TARGET_COMPOMENTS) ]]; then
    NCURSES_PKG=$(check_and_download "ncurses" "ncurses-$COMPOMENTS_NCURSES_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/ncurses/ncurses-$COMPOMENTS_NCURSES_VERSION.tar.gz")
    if [[ $? -ne 0 ]]; then
      echo -e "$NCURSES_PKG"
      exit 1
    fi
    if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
      tar -axvf "$NCURSES_PKG"
      NCURSES_DIR=$(ls -d ncurses-$COMPOMENTS_NCURSES_VERSION* | grep -v \.tar\.gz)
      cd $NCURSES_DIR
      cleanup_configure_cache

      # m4 do not support c23 now
      CC_SUPPORT_C23=1
      echo "int main() { return 0; }" | "$CC" -o /dev/null -x c -std=c23 -pipe - || CC_SUPPORT_C23=0
      if [[ $CC_SUPPORT_C23 -ne 0 ]]; then
        CC_SUPPORT_GNU17=1
        echo "int main() { return 0; }" | "$CC" -o /dev/null -x c -std=gnu17 -pipe - || CC_SUPPORT_GNU17=0
        if [[ $CC_SUPPORT_GNU17 -ne 0 ]]; then
          CFLAGS="$CFLAGS -std=gnu17"
        else
          CFLAGS="$CFLAGS -std=c17"
        fi
      fi

      # Pyhton require shared libraries
      # expected --with-xterm-kbs=DEL for linux-gnu
      env LDFLAGS="${LDFLAGS//\$/\$\$}" CFLAGS="-fPIC ${CFLAGS}" CXXFLAGS="-fPIC ${CXXFLAGS}" ./configure "--prefix=$INSTALL_PREFIX_PATH" "--with-pkg-config-libdir=$INSTALL_PREFIX_PATH/lib/pkgconfig" \
        --with-normal --without-debug --without-ada --with-termlib --with-bool=bool --enable-termcap \
        --disable-widec --enable-pc-files --with-cxx-binding --with-shared --with-cxx-shared \
        --enable-ext-colors --enable-ext-mouse --enable-bsdpad --enable-opaque-curses \
        --with-xterm-kbs=DEL \
        --with-terminfo-dirs=/etc/terminfo:/usr/share/terminfo:/lib/terminfo \
        --with-termpath=/etc/termcap:/usr/share/misc/termcap

      make $BUILD_THREAD_OPT O='$$$$O' || make O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: Build ncurse failed.\\033[39;49;0m"
        exit 1
      fi
      make install

      cleanup_configure_cache
      # Pyhton require shared libraries
      # expected --with-xterm-kbs=DEL for linux-gnu
      env LDFLAGS="${LDFLAGS//\$/\$\$}" CFLAGS="-fPIC ${CFLAGS}" CXXFLAGS="-fPIC ${CXXFLAGS}" ./configure "--prefix=$INSTALL_PREFIX_PATH" "--with-pkg-config-libdir=$INSTALL_PREFIX_PATH/lib/pkgconfig" \
        --with-normal --without-debug --without-ada --with-termlib --with-bool=bool --enable-termcap \
        --enable-widec --enable-pc-files --with-cxx-binding --with-shared --with-cxx-shared \
        --enable-ext-colors --enable-ext-mouse --enable-bsdpad --enable-opaque-curses \
        --with-xterm-kbs=DEL \
        --with-terminfo-dirs=/etc/terminfo:/usr/share/terminfo:/lib/terminfo \
        --with-termpath=/etc/termcap:/usr/share/misc/termcap

      make $BUILD_THREAD_OPT O='$$$$O' || make O='$$$$O'
      if [[ $? -ne 0 ]]; then
        echo -e "\\033[31;1mError: Build ncursew failed.\\033[39;49;0m"
        exit 1
      fi
      make install
      cd "$WORKING_DIR"
    fi
  fi
}
build_ncurses "$PREFIX_DIR"
if [[ $? -ne 0 ]]; then
  echo -e "\\033[31;1mError: Build ncurses failed.\\033[39;49;0m"
  exit 1
fi

# ------------------------ libtermcap alias of our libtinfo ------------------------
# gdb and readline probe tgetent with the order "termcap, tinfow, tinfo, ...", but ncurses does not install libtermcap.
# Without one in the toolchain gdb is linked against the system's libtermcap/libtinfo, while at run time the RPATH makes
# it load our libtinfo instead. Providing libtermcap as an alias of our libtinfo keeps linking and running consistent.
for NCURSES_LIB_DIR in "$PREFIX_DIR/lib64" "$PREFIX_DIR/lib"; do
  for NCURSES_LIB_TYPE in so a; do
    if [[ -e "$NCURSES_LIB_DIR/libtinfo.$NCURSES_LIB_TYPE" && ! -e "$NCURSES_LIB_DIR/libtermcap.$NCURSES_LIB_TYPE" ]]; then
      ln -s "libtinfo.$NCURSES_LIB_TYPE" "$NCURSES_LIB_DIR/libtermcap.$NCURSES_LIB_TYPE"
    fi
  done
done

# ------------------------ patch for global 6.6.5/Python linking error ------------------------
echo "int main() { return 0; }" | gcc -x c -ltinfow -o /dev/null - 2>/dev/null
if [[ $? -eq 0 ]]; then
  BUILD_TARGET_COMPOMENTS_PATCH_TINFO="-ltinfo -ltinfow"
else
  echo "int main() { return 0; }" | gcc -x c -ltinfo -o /dev/null - 2>/dev/null
  if [[ $? -eq 0 ]]; then
    BUILD_TARGET_COMPOMENTS_PATCH_TINFO="-ltinfo"
  else
    BUILD_TARGET_COMPOMENTS_PATCH_TINFO=0
  fi
fi

if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list libexpat $BUILD_TARGET_COMPOMENTS) ]]; then
  LIBEXPAT_PKG=$(check_and_download "expat" "expat-$COMPOMENTS_LIBEXPAT_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/libexpat/libexpat/releases/download/R_${COMPOMENTS_LIBEXPAT_VERSION//./_}/expat-$COMPOMENTS_LIBEXPAT_VERSION.tar.gz")
  if [[ $? -ne 0 ]]; then
    echo -e "$LIBEXPAT_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf "$LIBEXPAT_PKG"
    LIBEXPAT_DIR=$(ls -d expat-$COMPOMENTS_LIBEXPAT_VERSION* | grep -v \.tar\.gz)
    if [[ -e "$LIBEXPAT_DIR/build_jobs_dir" ]]; then
      rm -rf "$LIBEXPAT_DIR/build_jobs_dir"
    fi
    mkdir -p "$LIBEXPAT_DIR/build_jobs_dir"
    cd "$LIBEXPAT_DIR/build_jobs_dir"

    cmake .. -DCMAKE_POSITION_INDEPENDENT_CODE=YES "-DCMAKE_INSTALL_PREFIX=$PREFIX_DIR" -DEXPAT_BUILD_EXAMPLES=OFF -DEXPAT_BUILD_TESTS=OFF -DEXPAT_BUILD_DOCS=OFF -DEXPAT_BUILD_FUZZERS=OFF -DEXPAT_LARGE_SIZE=ON
    cmake --build . $BUILD_THREAD_OPT || cmake --build .
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build libexpat failed.\\033[39;49;0m"
      exit 1
    fi
    cmake --build . -- install

    cd "$WORKING_DIR"
  fi
fi

if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list libxcrypt $BUILD_TARGET_COMPOMENTS) ]]; then
  LIBXCRYPT_PKG=$(check_and_download "libxcrypt" "libxcrypt-$COMPOMENTS_LIBXCRYPT_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/besser82/libxcrypt/archive/v$COMPOMENTS_LIBXCRYPT_VERSION.tar.gz" "libxcrypt-$COMPOMENTS_LIBXCRYPT_VERSION.tar.gz")
  if [[ $? -ne 0 ]]; then
    echo -e "$LIBXCRYPT_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf "$LIBXCRYPT_PKG"
    LIBXCRYPT_DIR=$(ls -d libxcrypt-$COMPOMENTS_LIBXCRYPT_VERSION* | grep -v \.tar\.gz)
    cd "$LIBXCRYPT_DIR"
    cleanup_configure_cache

    ./autogen.sh
    env LDFLAGS="${LDFLAGS//\$/\$\$}" ./configure "--prefix=$PREFIX_DIR" --with-pic=yes
    make $BUILD_THREAD_OPT || make
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build libxcrypt failed.\\033[39;49;0m"
      exit 1
    fi
    make install

    cd "$WORKING_DIR"
  fi
fi

if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list gdbm $BUILD_TARGET_COMPOMENTS) ]]; then
  GDBM_PKG=$(check_and_download "gdbm" "gdbm-*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/gdbm/gdbm-$COMPOMENTS_GDBM_VERSION.tar.gz")
  if [[ $? -ne 0 ]]; then
    echo -e "$GDBM_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf "$GDBM_PKG"
    GDBM_DIR=$(ls -d gdbm-* | grep -v \.tar\.gz)
    cd "$GDBM_DIR"
    cleanup_configure_cache

    # add -fcommon to solve multiple definition of `parseopt_program_args'
    if [[ "$BUILD_TARGET_COMPOMENTS_PATCH_TINFO" != "0" ]]; then
      env "LIBS=$LIBS $BUILD_TARGET_COMPOMENTS_PATCH_TINFO" CFLAGS="$CFLAGS -fcommon" LDFLAGS="${LDFLAGS//\$/\$\$}" ./configure "--prefix=$PREFIX_DIR" --with-pic=yes --enable-libgdbm-compat
    else
      env CFLAGS="$CFLAGS -fcommon" LDFLAGS="${LDFLAGS//\$/\$\$}" ./configure "--prefix=$PREFIX_DIR" --with-pic=yes --enable-libgdbm-compat
    fi
    make $BUILD_THREAD_OPT || make
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build gdbm failed.\\033[39;49;0m"
      exit 1
    fi
    make install

    cd "$WORKING_DIR"
  fi
fi

if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list readline $BUILD_TARGET_COMPOMENTS) ]]; then
  READLINE_PKG=$(check_and_download "readline" "readline-$COMPOMENTS_READLINE_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/readline/readline-$COMPOMENTS_READLINE_VERSION.tar.gz")
  if [[ $? -ne 0 ]]; then
    echo -e "$READLINE_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf "$READLINE_PKG"
    READLINE_DIR=$(ls -d readline-$COMPOMENTS_READLINE_VERSION* | grep -v \.tar\.gz)
    cd "$READLINE_DIR"
    cleanup_configure_cache

    if [[ "$BUILD_TARGET_COMPOMENTS_PATCH_TINFO" != "0" ]]; then
      env "LIBS=$LIBS $BUILD_TARGET_COMPOMENTS_PATCH_TINFO" LDFLAGS="${LDFLAGS_WITH_DEFAULT_LINKER//\$/\$\$} -static" CFLAGS="${CFLAGS} -fPIC" ./configure "--prefix=$PREFIX_DIR" --with-pic=yes --enable-static=yes --enable-shared=no \
        --enable-multibyte --with-curses
    else
      env LDFLAGS="${LDFLAGS_WITH_DEFAULT_LINKER//\$/\$\$} -static" CFLAGS="${CFLAGS} -fPIC" ./configure "--prefix=$PREFIX_DIR" --with-pic=yes --enable-static=yes --enable-shared=no \
        --enable-multibyte --with-curses
    fi
    env LDFLAGS="${LDFLAGS_WITH_DEFAULT_LINKER//\$/\$\$} -static" CFLAGS="${CFLAGS} -fPIC" make $BUILD_THREAD_OPT || env LDFLAGS="${LDFLAGS_WITH_DEFAULT_LINKER//\$/\$\$} -static" CFLAGS="${CFLAGS} -fPIC" make
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build readline failed.\\033[39;49;0m"
      exit 1
    fi
    env LDFLAGS="${LDFLAGS_WITH_DEFAULT_LINKER//\$/\$\$} -static" make install

    cd "$WORKING_DIR"
  fi
fi

# bootstrap bison, because it may depend on readline and libiconv
build_bison "$PREFIX_DIR"

# ======================= install sqlite (python 的 sqlite3 模块用) =======================
if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list sqlite $BUILD_TARGET_COMPOMENTS) ]]; then
  SQLITE_PKG=$(check_and_download "sqlite" "sqlite-autoconf-$COMPOMENTS_SQLITE_VERSION.tar.gz" "$COMPOMENTS_SQLITE_URL")
  if [[ $? -ne 0 ]]; then
    echo -e "$SQLITE_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf "$SQLITE_PKG"
    SQLITE_DIR=$(ls -d sqlite-autoconf-$COMPOMENTS_SQLITE_VERSION* | grep -v \.tar\.gz)
    cd $SQLITE_DIR
    cleanup_configure_cache

    # sqlite-autoconf 的 configure 是 autosetup 生成的，不接受 --with-pic (CFLAGS 里已经带了 -fPIC)。
    # 它的 Makefile 除了 configure 记录的 LDFLAGS 外还直接展开环境变量 LDFLAGS，而 make 会把 $ORIGIN 的 $O 当成变量，
    # 所以传给 configure 和 make 的 LDFLAGS 都要用 make 的写法($$)
    SQLITE_LDFLAGS="${LDFLAGS//\$/\$\$}"
    env LDFLAGS="$SQLITE_LDFLAGS" ./configure "--prefix=$PREFIX_DIR"
    env LDFLAGS="$SQLITE_LDFLAGS" make $BUILD_THREAD_OPT || env LDFLAGS="$SQLITE_LDFLAGS" make
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build sqlite failed.\\033[39;49;0m"
      exit 1
    fi
    make install

    cd "$WORKING_DIR"
  fi
fi

# ======================= install bzip2 (python 的 bz2 模块用) =======================
if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list bzip2 $BUILD_TARGET_COMPOMENTS) ]]; then
  BZIP2_PKG=$(check_and_download "bzip2" "bzip2-$COMPOMENTS_BZIP2_VERSION.tar.gz" "https://sourceware.org/pub/bzip2/bzip2-$COMPOMENTS_BZIP2_VERSION.tar.gz")
  if [[ $? -ne 0 ]]; then
    echo -e "$BZIP2_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf "$BZIP2_PKG"
    BZIP2_DIR=$(ls -d bzip2-$COMPOMENTS_BZIP2_VERSION* | grep -v \.tar\.gz)
    cd $BZIP2_DIR
    make clean || true

    # bzip2 没有 configure 脚本: 动态库由 Makefile-libbz2_so 生成，静态库、头文件和工具由 install 目标安装
    make $BUILD_THREAD_OPT -f Makefile-libbz2_so CC="$CC" CFLAGS="${CFLAGS}" ||
      make -f Makefile-libbz2_so CC="$CC" CFLAGS="${CFLAGS}"
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build bzip2 shared library failed.\\033[39;49;0m"
      exit 1
    fi
    make $BUILD_THREAD_OPT CC="$CC" CFLAGS="${CFLAGS}" LDFLAGS="${LDFLAGS//\$/\$\$}" ||
      make CC="$CC" CFLAGS="${CFLAGS}" LDFLAGS="${LDFLAGS//\$/\$\$}"
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build bzip2 failed.\\033[39;49;0m"
      exit 1
    fi
    make install PREFIX="$PREFIX_DIR"
    # Makefile-libbz2_so 生成带 soname(libbz2.so.1.0)的 libbz2.so.<版本> 和 libbz2.so.1.0 这个链接，再补一个 libbz2.so 供链接用
    cp -f "libbz2.so.$COMPOMENTS_BZIP2_VERSION" "$PREFIX_DIR/lib/"
    ln -sf "libbz2.so.$COMPOMENTS_BZIP2_VERSION" "$PREFIX_DIR/lib/libbz2.so.1.0"
    ln -sf "libbz2.so.$COMPOMENTS_BZIP2_VERSION" "$PREFIX_DIR/lib/libbz2.so"

    cd "$WORKING_DIR"
  fi
fi

# ======================= install mpdecimal (python 的 _decimal 模块用) =======================
if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list mpdecimal $BUILD_TARGET_COMPOMENTS) ]]; then
  MPDECIMAL_PKG=$(check_and_download "mpdecimal" "mpdecimal-$COMPOMENTS_MPDECIMAL_VERSION.tar.gz" "$COMPOMENTS_MPDECIMAL_URL")
  if [[ $? -ne 0 ]]; then
    echo -e "$MPDECIMAL_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf "$MPDECIMAL_PKG"
    MPDECIMAL_DIR=$(ls -d mpdecimal-$COMPOMENTS_MPDECIMAL_VERSION* | grep -v \.tar\.gz)
    cd $MPDECIMAL_DIR
    cleanup_configure_cache

    # 和 sqlite 一样，它的 Makefile 直接展开环境变量 LDFLAGS，所以传给 configure 和 make 的都要用 make 的写法($$)。
    # python 的 configure 用 pkg-config 找 libmpdec(>= 2.5.0)，libmpdec.pc 由 make install 装到 lib/pkgconfig 下
    MPDECIMAL_LDFLAGS="${LDFLAGS//\$/\$\$}"
    env LDFLAGS="$MPDECIMAL_LDFLAGS" ./configure "--prefix=$PREFIX_DIR"
    env LDFLAGS="$MPDECIMAL_LDFLAGS" make $BUILD_THREAD_OPT || env LDFLAGS="$MPDECIMAL_LDFLAGS" make
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build mpdecimal failed.\\033[39;49;0m"
      exit 1
    fi
    make install

    cd "$WORKING_DIR"
  fi
fi

# ======================= install gdb =======================
function build_python() {
  INSTALL_PREFIX_PATH="$1"
  shift

  PYTHON_PKG=$(check_and_download "python" "Python-$COMPOMENTS_PYTHON_VERSION*.tar.xz" "https://www.python.org/ftp/python/$COMPOMENTS_PYTHON_VERSION/Python-$COMPOMENTS_PYTHON_VERSION.tar.xz")
  if [[ $? -ne 0 ]]; then
    echo -e "$PYTHON_PKG"
    exit 1
  fi
  PYYAML_PKG=$(check_and_download "pyyaml" "pyyaml-$COMPOMENTS_PYYAML_VERSION.tar.gz" "$REPOSITORY_MIRROR_URL_GITHUB/yaml/pyyaml/archive/refs/tags/$COMPOMENTS_PYYAML_VERSION.tar.gz" "pyyaml-$COMPOMENTS_PYYAML_VERSION.tar.gz")
  if [[ $? -ne 0 ]]; then
    echo -e "$PYYAML_PKG"
    exit 1
  fi

  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf $PYTHON_PKG
    PYTHON_DIR=$(ls -d Python-$COMPOMENTS_PYTHON_VERSION* | grep -v \.tar.xz)
    cd $PYTHON_DIR
    # --enable-optimizations require gcc 8.1.0 or later
    PYTHON_CONFIGURE_OPTIONS=("--prefix=$INSTALL_PREFIX_PATH" "--enable-optimizations" "--with-ensurepip=install" "--enable-shared" "--with-dbmliborder=gdbm:ndbm:bdb")
    if [[ ! -z "$OPENSSL_INSTALL_DIR" ]]; then
      PYTHON_CONFIGURE_OPTIONS=(${PYTHON_CONFIGURE_OPTIONS[@]} "--with-openssl=$OPENSSL_INSTALL_DIR")
    fi
    cleanup_configure_cache

    if [[ "$BUILD_TARGET_COMPOMENTS_PATCH_TINFO" != "0" ]]; then
      env "LIBS=$LIBS $BUILD_TARGET_COMPOMENTS_PATCH_TINFO" LDFLAGS="${LDFLAGS//\$/\$\$}" CFLAGS="-fPIC ${CFLAGS}" CXXFLAGS="-fPIC ${CXXFLAGS}" ./configure ${PYTHON_CONFIGURE_OPTIONS[@]} "$@"
    else
      env LDFLAGS="${LDFLAGS//\$/\$\$}" CFLAGS="-fPIC ${CFLAGS}" CXXFLAGS="-fPIC ${CXXFLAGS}" ./configure ${PYTHON_CONFIGURE_OPTIONS[@]} "$@"
    fi
    make $BUILD_THREAD_OPT || make
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build python failed.\\033[39;49;0m"
      exit 1
    fi
    make install
    cd "$WORKING_DIR"

    # PyYAML 装进刚装好的 python，然后检查上面装的那些库对应的模块是不是都编出来了
    tar -axvf "$PYYAML_PKG"
    PYTHON_BIN="$INSTALL_PREFIX_PATH/bin/python3"
    if [[ ! -x "$PYTHON_BIN" ]]; then
      PYTHON_BIN="$(ls "$INSTALL_PREFIX_PATH"/bin/python3.* 2>/dev/null | head -n 1)"
    fi
    install_pyyaml "$PYTHON_BIN" "$WORKING_DIR/pyyaml-$COMPOMENTS_PYYAML_VERSION"
    if ! python_modules_ok "$PYTHON_BIN" 1; then
      echo -e "\\033[31;1mError: python ($PYTHON_BIN) was built without the modules listed above. They need the libraries this script installs before python (sqlite, bzip2, mpdecimal, xz, zstd, libffi, ncurses, readline, gdbm, ...), which a restricted -t list does not build. See also the end of the configure output.\\033[39;49;0m"
      exit 1
    fi
  fi
}

if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list gdb $BUILD_TARGET_COMPOMENTS) ]]; then
  # =======================  先尝试编译安装体验版本python(--disable-gil)  =======================
  build_python "$PREFIX_DIR/experimental" "--disable-gil"

  # =======================  再尝试正常编译安装python  =======================
  build_python "$PREFIX_DIR"

  # ======================= 正式安装GDB =======================
  GDB_DEPS_OPT=(${GDB_DEPS_OPT[@]} "--with-python=$INSTALL_PREFIX_PATH/bin/python3")
  GDB_PKG=$(check_and_download "gdb" "gdb-$COMPOMENTS_GDB_VERSION*.tar.xz" "$REPOSITORY_MIRROR_URL_GNU/gdb/gdb-$COMPOMENTS_GDB_VERSION.tar.xz")
  if [[ $? -ne 0 ]]; then
    echo -e "$GDB_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf $GDB_PKG
    GDB_DIR=$(ls -d gdb-$COMPOMENTS_GDB_VERSION* | grep -v \.tar\.xz)
    cd $GDB_DIR

    if [[ $COMPOMENTS_GDB_STATIC_BUILD -ne 0 ]]; then
      COMPOMENTS_GDB_STATIC_BUILD_LDFLAGS="-static ${LDFLAGS//\$/\$\$}"
    else
      COMPOMENTS_GDB_STATIC_BUILD_LDFLAGS="${LDFLAGS//\$/\$\$}"
    fi
    if [[ -e build_jobs_dir ]]; then
      rm -rf build_jobs_dir
    fi
    mkdir -p build_jobs_dir
    cd build_jobs_dir
    cleanup_configure_cache

    if [[ $COMPOMENTS_LIBSSP_ENABLE -ne 0 ]]; then
      GDB_DEPS_OPT=(${GDB_DEPS_OPT[@]} --enable-libssp)
    fi

    if [[ $SYS_LONG_BIT -ne 32 ]] && [[ -e "$PREFIX_DIR/multilib/$SYS_LONG_BIT" ]] && [[ -e "$PREFIX_DIR/multilib/32" ]]; then
      BDWGC_PREBIUILT="--with-target-bdw-gc=$PREFIX_DIR/multilib/$SYS_LONG_BIT,32=$PREFIX_DIR/multilib/32"
    else
      BDWGC_PREBIUILT="--with-target-bdw-gc=$PREFIX_DIR/multilib/$SYS_LONG_BIT"
    fi

    env LDFLAGS="$COMPOMENTS_GDB_STATIC_BUILD_LDFLAGS" CFLAGS="-fPIC ${CFLAGS}" CXXFLAGS="-fPIC ${CXXFLAGS}" ../configure \
      --prefix=$PREFIX_DIR --with-gmp=$PREFIX_DIR --with-mpc=$PREFIX_DIR --with-mpfr=$PREFIX_DIR \
      --with-isl=$PREFIX_DIR $BDWGC_PREBIUILT --enable-build-with-cxx --enable-gold --enable-libada \
      --enable-objc-gc --enable-lto --enable-vtable-verify --with-curses=$PREFIX_DIR $BDWGC_PREBIUILT \
      --with-liblzma-prefix=$PREFIX_DIR --with-libexpat-prefix=$PREFIX_DIR --with-libiconv-prefix=$PREFIX_DIR \
      ${GDB_DEPS_OPT[@]} $BUILD_TARGET_CONF_OPTION
    env LDFLAGS="$COMPOMENTS_GDB_STATIC_BUILD_LDFLAGS" CFLAGS="-fPIC ${CFLAGS}" CXXFLAGS="-fPIC ${CXXFLAGS}" make $BUILD_THREAD_OPT O='$$$$O' ||
      env LDFLAGS="$COMPOMENTS_GDB_STATIC_BUILD_LDFLAGS" CFLAGS="-fPIC ${CFLAGS}" CXXFLAGS="-fPIC ${CXXFLAGS}" make O='$$$$O'
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mError: Build gdb failed.\\033[39;49;0m"
      exit 1
    fi
    env LDFLAGS="$COMPOMENTS_GDB_STATIC_BUILD_LDFLAGS" CFLAGS="-fPIC ${CFLAGS}" CXXFLAGS="-fPIC ${CXXFLAGS}" make install O='$$$$O'
    cd "$WORKING_DIR"

    if [[ ! -e "$PREFIX_DIR/bin/gdb" ]]; then
      echo -e "\\033[31;1mError: Build gdb failed.\\033[39;49;0m"
    fi
  fi
fi

# ======================= install global tool =======================
if [[ -z "$BUILD_TARGET_COMPOMENTS" ]] || [[ "0" == $(is_in_list global $BUILD_TARGET_COMPOMENTS) ]]; then
  GLOBAL_PKG=$(check_and_download "global" "global-$COMPOMENTS_GLOBAL_VERSION*.tar.gz" "$REPOSITORY_MIRROR_URL_GNU/global/global-$COMPOMENTS_GLOBAL_VERSION.tar.gz")
  if [ $? -ne 0 ]; then
    echo -e "$GLOBAL_PKG"
    exit 1
  fi
  if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
    tar -axvf $GLOBAL_PKG
    GLOBAL_DIR=$(ls -d global-$COMPOMENTS_GLOBAL_VERSION* | grep -v \.tar\.gz)
    cd $GLOBAL_DIR
    cleanup_configure_cache

    # patch for global 6.6.5 linking error
    if [[ "$BUILD_TARGET_COMPOMENTS_PATCH_TINFO" != "0" ]]; then
      env "LIBS=$LIBS $BUILD_TARGET_COMPOMENTS_PATCH_TINFO" LDFLAGS="${LDFLAGS//\$/\$\$}" ./configure --prefix=$PREFIX_DIR --with-pic=yes
    else
      env LDFLAGS="${LDFLAGS//\$/\$\$}" ./configure --prefix=$PREFIX_DIR --with-pic=yes
    fi
    make $BUILD_THREAD_OPT && make install
    cd "$WORKING_DIR"
  fi
fi

# 应该就编译完啦
# 64位系统内，如果编译java支持的话可能在gmp上会有问题，可以用这个选项关闭java支持 --enable-languages=c,c++,objc,obj-c++,fortran,ada
# 再把$PREFIX_DIR/bin放到PATH
# $PREFIX_DIR/lib （如果是64位机器还有$PREFIX_DIR/lib64）[另外还有$PREFIX_DIR/libexec我也不知道要不要加，反正我加了]放到LD_LIBRARY_PATH或者/etc/ld.so.conf里
# 再执行ldconfig就可以用新的gcc啦
echo '#!/bin/bash
' >"$PREFIX_DIR/load-gcc-envs.sh"
echo "GCC_HOME_DIR=\"$PREFIX_DIR\"" >>"$PREFIX_DIR/load-gcc-envs.sh"
echo 'if [[ ! ( "$LD_LIBRARY_PATH" =~ (^|:)"$GCC_HOME_DIR/lib"(:|$) ) ]]; then
  if [[ -z "$LD_LIBRARY_PATH" ]]; then
    export LD_LIBRARY_PATH="$GCC_HOME_DIR/lib64:$GCC_HOME_DIR/lib" ;
  else
    export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:$GCC_HOME_DIR/lib64:$GCC_HOME_DIR/lib" ;
  fi
fi

if [[ ! ( "$PATH" =~ (^|:)"$GCC_HOME_DIR/bin"(:|$) ) ]]; then
  export PATH="$GCC_HOME_DIR/bin:$PATH" ;
fi

if [[ $# -gt 0 ]]; then
  env CC="$GCC_HOME_DIR/bin/gcc"        \
  CXX="$GCC_HOME_DIR/bin/g++"           \
  AR="$GCC_HOME_DIR/bin/ar"             \
  AS="$GCC_HOME_DIR/bin/as"             \
  LD="$(which ld.gold || which ld)"     \
  RANLIB="$GCC_HOME_DIR/bin/ranlib"     \
  NM="$GCC_HOME_DIR/bin/nm"             \
  STRIP="$GCC_HOME_DIR/bin/strip"       \
  OBJCOPY="$GCC_HOME_DIR/bin/objcopy"   \
  OBJDUMP="$GCC_HOME_DIR/bin/objdump"   \
  READELF="$GCC_HOME_DIR/bin/readelf"   \
  "$@"
fi
' >>"$PREFIX_DIR/load-gcc-envs.sh"
chmod +x "$PREFIX_DIR/load-gcc-envs.sh"

echo '#!/bin/bash
' >"$PREFIX_DIR/load-gcc-envs-no-default.sh"

echo "GCC_HOME_DIR=\"$PREFIX_DIR\"" >>"$PREFIX_DIR/load-gcc-envs-no-default.sh"
echo 'if [[ ! ( "$PATH" =~ (^|:)"$GCC_HOME_DIR/bin"(:|$) ) ]]; then
  export PATH="$PATH:$GCC_HOME_DIR/bin" ;
fi

' >>"$PREFIX_DIR/load-gcc-envs-no-default.sh"
chmod +x "$PREFIX_DIR/load-gcc-envs-no-default.sh"

echo "# -*- python -*-
import sys
import os
import glob

for stdcxx_path in glob.glob('$PREFIX_DIR/share/gcc-*/python'):
    dir_ = os.path.expanduser(stdcxx_path)
if os.path.exists(dir_) and not dir_ in sys.path:
    sys.path.insert(0, dir_)
    from libstdcxx.v6.printers import register_libstdcxx_printers
    register_libstdcxx_printers(None)
" >"$PREFIX_DIR/load-libstdc++-gdb-printers.py"
chmod +x "$PREFIX_DIR/load-libstdc++-gdb-printers.py"

if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
  echo -e "\\033[33;1mAddition, run the cmds below to add environment var(s).\\033[39;49;0m"
  echo -e "\\033[31;1mexport PATH=$PATH\\033[39;49;0m"
  echo -e "\\033[31;1mexport LD_LIBRARY_PATH=$LD_LIBRARY_PATH\\033[39;49;0m"
  echo -e "\tor you can add $PREFIX_DIR/lib, $PREFIX_DIR/lib64 (if in x86_64) and $PREFIX_DIR/libexec to file [/etc/ld.so.conf] and then run [ldconfig]"
  echo -e "\\033[33;1mBuild Gnu Compile Collection done.\\033[39;49;0m"
  echo -e "If you want to use openssl $COMPOMENTS_OPENSSL_VERSION built by this toolchain, just add \\033[33;1m$PREFIX_DIR/internal-packages\\033[0m to search path."

  PAKCAGE_NAME="$(dirname "$PREFIX_DIR")"
  PAKCAGE_NAME="${PAKCAGE_NAME//\//-}-gcc"
  if [[ "x${PAKCAGE_NAME:0:1}" == "x-" ]]; then
    PAKCAGE_NAME="${PAKCAGE_NAME:1}"
  fi
  mkdir -p "$PREFIX_DIR/SPECS"
  echo "Name:           $PAKCAGE_NAME
Version:        $COMPOMENTS_GCC_VERSION
Release:        1%{?dist}
Summary:        gcc $COMPOMENTS_GCC_VERSION

Group:          Development Tools
License:        BSD
URL:            $REPOSITORY_MIRROR_URL_GITHUB/owent-utils/bash-shell/tree/master/GCC%20Installer
BuildRoot:      %_topdir/BUILDROOT
Prefix:         $PREFIX_DIR
# Source0:

# BuildRequires:
Requires:       gcc,make

%description
gcc $COMPOMENTS_GCC_VERSION

%install
  mkdir -p %{buildroot}$(dirname "$PREFIX_DIR")
  ln -s $PREFIX_DIR %{buildroot}$PREFIX_DIR
  exit 0

%files
%defattr  (-,root,root,0755)
$PREFIX_DIR/*
%exclude $PREFIX_DIR

%global __requires_exclude_from ^$PREFIX_DIR/.*

%global __provides_exclude_from ^$PREFIX_DIR/.*

" >"$PREFIX_DIR/SPECS/rpm.spec"

  echo "Using:"
  echo "    mkdir -pv \$HOME/rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}"
  echo "    cd $PREFIX_DIR && rpmbuild -bb --target=x86_64 SPECS/rpm.spec"
  echo "to build rpm package."

else
  echo -e "\\033[35;1mAll packages downloaded.\\033[39;49;0m"
fi
