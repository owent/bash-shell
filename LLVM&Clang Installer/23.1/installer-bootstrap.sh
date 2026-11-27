#!/bin/bash

# Dependency: libxml2-devel ncurses-devel swig bison(swig is built from git)
# python comes from the toolchain of the compiler (e.g. GCC Installer/gcc-16, which also builds the libraries python
# needs); it is only built here when the compiler does not bring one.
set -x

# ======================================= 配置 =======================================
LLVM_VERSION=23.1.6
LLVM_INSTALLER_VERSION=${LLVM_VERSION%.*}
LLVM_PATCH_FILES=(
  "https://raw.githubusercontent.com/owent-utils/bash-shell/main/LLVM%26Clang%20Installer/$LLVM_INSTALLER_VERSION/bolt-disable-emit-relocs.patch"
)
COMPOMENTS_LIBEDIT_VERSION=20260512-3.1
COMPOMENTS_ZLIB_VERSION=1.4
COMPOMENTS_LIBFFI_VERSION=3.8.2
COMPOMENTS_LIBXML2_VERSION=2.15.4
COMPOMENTS_PYTHON_VERSION=3.15.2
# same version as GCC Installer/gcc-16
COMPOMENTS_PYYAML_VERSION=6.0.4
COMPOMENTS_SWIG_VERSION=v4.5.1
COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION=0.27
PREFIX_DIR=/usr/local/llvm-$LLVM_VERSION
# Build LLVM's own libc into <prefix>/llvm-libc-sysroot with the wrapper bin/llvm-libc-clang, set BUILD_WITH_LIBC=0 to skip it
BUILD_WITH_LIBC=1

# ======================= 非交叉编译 =======================
CHECK_TOTAL_MEMORY=$(cat /proc/meminfo | grep MemTotal | awk '{print $2}')
CHECK_AVAILABLE_MEMORY=$(cat /proc/meminfo | grep MemAvailable | awk '{print $2}')
BUILD_DOWNLOAD_ONLY=0
BUILD_USE_SHM=0
BUILD_USE_LD=""
BUILD_USE_GCC_TOOLCHAIN=""
BUILD_TYPE="Release"
BUILD_STAGE_CACHE_FILE="$PWD/distribution-stage1.cmake"
BUILD_INSTALL_TARGETS="stage2-install-distribution"
LINK_JOBS_MAX_NUMBER=0

# ======================= 并发数: 不超过CPU核心数, 也不超过可用内存能支撑的作业数 =======================
# 两个阶段里最吃内存的是第二阶段编译 mlir/clang, 单个编译作业峰值接近 3GB, 平均每个作业 1GB 多一点
#   LLVM_PARALLEL_JOB_MEMORY_MB        每个编译作业按多少内存估算(默认1280), 设为 0 则不按内存限制
#   LLVM_PARALLEL_RESERVED_MEMORY_MB   留给系统和其他程序的内存(默认2048)
#   LLVM_PARALLEL_BUILD_MAX_JOBS       并发编译作业数的上限
#   LLVM_PARALLEL_LINK_JOBS            并行链接的个数
#   LLVM_PARALLEL_LINK_MAX_JOBS        没有指定 LLVM_PARALLEL_LINK_JOBS 时, 自动计算的并行链接个数的上限
BUILD_JOBS_MAX_NUMBER=$(nproc)
if [[ "x$LLVM_PARALLEL_JOB_MEMORY_MB" == "x" ]]; then
  LLVM_PARALLEL_JOB_MEMORY_MB=1280
fi
if [[ "x$LLVM_PARALLEL_RESERVED_MEMORY_MB" == "x" ]]; then
  LLVM_PARALLEL_RESERVED_MEMORY_MB=2048
fi
if [[ $LLVM_PARALLEL_JOB_MEMORY_MB -gt 0 && "x$CHECK_AVAILABLE_MEMORY" != "x" ]]; then
  # CHECK_AVAILABLE_MEMORY is read from /proc/meminfo and is in KB
  let BUILD_JOBS_BY_MEMORY=($CHECK_AVAILABLE_MEMORY / 1024-$LLVM_PARALLEL_RESERVED_MEMORY_MB)/$LLVM_PARALLEL_JOB_MEMORY_MB
  if [[ $BUILD_JOBS_BY_MEMORY -lt 1 ]]; then
    BUILD_JOBS_BY_MEMORY=1
  fi
  if [[ $BUILD_JOBS_MAX_NUMBER -gt $BUILD_JOBS_BY_MEMORY ]]; then
    BUILD_JOBS_MAX_NUMBER=$BUILD_JOBS_BY_MEMORY
  fi
fi
if [[ "x$LLVM_PARALLEL_BUILD_MAX_JOBS" != "x" ]]; then
  if [[ $BUILD_JOBS_MAX_NUMBER -gt $LLVM_PARALLEL_BUILD_MAX_JOBS ]]; then
    BUILD_JOBS_MAX_NUMBER=$LLVM_PARALLEL_BUILD_MAX_JOBS
  fi
fi
BUILD_JOBS_OPTION="-j$BUILD_JOBS_MAX_NUMBER"

# ======================= ThinLTO =======================
# 第二阶段开启了 ThinLTO, lld 在每次链接里默认按CPU核心数开线程, 多个链接同时跑会把内存吃光.
# 这里把并发数平均分给各个并行链接: 默认一次只跑一个链接, 并发数每多 16 个才多一个并行链接.
#   每个链接的 ThinLTO 线程数 = 并发编译作业数 / 并行链接个数
if [[ "x$LLVM_PARALLEL_LINK_JOBS" != "x" ]]; then
  LINK_JOBS_MAX_NUMBER=$LLVM_PARALLEL_LINK_JOBS
else
  let LINK_JOBS_MAX_NUMBER=$BUILD_JOBS_MAX_NUMBER/16
  if [[ $LINK_JOBS_MAX_NUMBER -lt 1 ]]; then
    LINK_JOBS_MAX_NUMBER=1
  fi
  if [[ "x$LLVM_PARALLEL_LINK_MAX_JOBS" != "x" && $LINK_JOBS_MAX_NUMBER -gt $LLVM_PARALLEL_LINK_MAX_JOBS ]]; then
    LINK_JOBS_MAX_NUMBER=$LLVM_PARALLEL_LINK_MAX_JOBS
  fi
fi
THINLTO_JOBS=$(($BUILD_JOBS_MAX_NUMBER / $LINK_JOBS_MAX_NUMBER))
if [[ $THINLTO_JOBS -lt 1 ]]; then
  THINLTO_JOBS=1
fi

# ======================= 内存大于13GB，使用动态链接库（linking libLLVM-XXX.so的时候会消耗巨量内存） =======================
if [[ -z "$CHECK_AVAILABLE_MEMORY" ]]; then
  CHECK_AVAILABLE_MEMORY=0
fi

if [[ -z "$CHECK_TOTAL_MEMORY" ]]; then
  CHECK_TOTAL_MEMORY=0
fi

BUILD_LDFLAGS="-Wl,-rpath=\$ORIGIN:\$ORIGIN/../lib64:\$ORIGIN/../lib:$PREFIX_DIR/lib64:$PREFIX_DIR/lib"
# See https://stackoverflow.com/questions/42344932/how-to-include-correctly-wl-rpath-origin-linker-argument-in-a-makefile
if [[ "owent$LDFLAGS" == "owent" ]]; then
  export LDFLAGS="$BUILD_LDFLAGS"
else
  export LDFLAGS="$LDFLAGS $BUILD_LDFLAGS"
fi
export ORIGIN='$ORIGIN'
if [[ ! -z "$BUILD_LLVM_LLVM_OPTION" ]]; then
  if [[ -z "$BUILD_LLVM_PATCHED_OPTION" ]]; then
    BUILD_LLVM_PATCHED_OPTION="$BUILD_LLVM_PATCHED_OPTION $BUILD_LLVM_LLVM_OPTION"
  else
    BUILD_LLVM_PATCHED_OPTION="$BUILD_LLVM_LLVM_OPTION"
  fi
fi
export BUILD_LLVM_PATCHED_OPTION="$BUILD_LLVM_PATCHED_OPTION"

if [[ -z "$CC" ]]; then
  CC=$(which gcc)
  if [[ $? -eq 0 ]]; then
    CXX="$(dirname $CC)/g++"
  else
    CC=$(which clang)
    if [[ $? -eq 0 ]]; then
      CXX="$(dirname $CC)/clang++"
    else
      echo -e "\\033[32;1mCan not find gcc or clang.\\033[39;49;0m"
      exit 1
    fi
  fi
fi

TEST_SYSTEM_LIBRARIES=(rt pthread dl m)
for TEST_LIB in ${TEST_SYSTEM_LIBRARIES[@]}; do
  echo "#include <cstdio>
int main() { return 0; }" | "$CXX" -o /dev/null -x c++ -l$TEST_LIB -pipe -
  if [[ $? -eq 0 ]]; then
    if [[ -z "$LDFLAGS" ]]; then
      export LDFLAGS="-l$TEST_LIB"
    else
      export LDFLAGS="$LDFLAGS -l$TEST_LIB"
    fi
  fi
done
export LDFLAGS="$LDFLAGS"

ORIGIN_COMPILER_CC="$(readlink -f "$CC")"
ORIGIN_COMPILER_CXX="$(readlink -f "$CXX")"
ORIGIN_COMPILER_PREFIX_DIR="$(dirname "$ORIGIN_COMPILER_CC")"
ORIGIN_COMPILER_PREFIX_DIR="$(dirname "$ORIGIN_COMPILER_PREFIX_DIR")"

BOOTSTRAP_BUILD_USE_LD=lld
echo '
#include <stdio.h>
int main() {
    puts("test mold");
    return 0;
}
' >contest.tmp.c
$CC -o contest.tmp.exe -O2 -fuse-ld=mold contest.tmp.c
if [[ $? -eq 0 ]]; then
  BUILD_USE_LD="mold"
fi

if [[ -z "$BUILD_USE_LD" ]]; then
  echo '
#include <stdio.h>
int main() {
    puts("test ld.gold");
    return 0;
}
' >contest.tmp.c
  $CC -o contest.tmp.exe -O2 -fuse-ld=gold contest.tmp.c
  if [[ $? -eq 0 ]]; then
    BUILD_USE_LD="gold"
  fi
fi
rm -f contest.tmp.exe contest.tmp.c

BUILD_USE_LD_SEARCH_LDFLAGS=""
if [[ ! -z "$BUILD_USE_LD" ]]; then
  if [[ "$BUILD_USE_LD" == "mold" ]]; then
    MOLD_DIR="$(dirname "$(which mold)")"
    MOLD_PREFIX_DIR="$(dirname "$MOLD_DIR")"
    if [[ -e "$MOLD_PREFIX_DIR/libexec/mold" ]]; then
      BUILD_USE_LD_SEARCH_LDFLAGS=" -B$MOLD_PREFIX_DIR/libexec/mold"
    fi
    BUILD_USE_LD_SEARCH_LDFLAGS="$BUILD_USE_LD_SEARCH_LDFLAGS -B$MOLD_DIR"
    BUILD_USE_LD_ALL_LDFLAGS="${BUILD_USE_LD_SEARCH_LDFLAGS} -fuse-ld=mold"
  elif [[ "$BUILD_USE_LD" == "gold" ]]; then
    LD_GOLD_DIR="$(dirname "$(which ld.gold)")"
    BUILD_USE_LD_SEARCH_LDFLAGS=" -B$LD_GOLD_DIR"
    BUILD_USE_LD_ALL_LDFLAGS="${BUILD_USE_LD_SEARCH_LDFLAGS} -fuse-ld=gold"
  fi
fi

# ======================= 检测完后等待时间 =======================
CHECK_INFO_SLEEP=3

# ======================= 安装目录初始化/工作目录清理 =======================
while getopts "b:cde:g:hi:j:np:s-" OPTION; do
  case $OPTION in
  p)
    PREFIX_DIR="$OPTARG"
    ;;
  b)
    BUILD_TYPE="$OPTARG"
    ;;
  c)
    for CLEANUP_DIR in $(find . -maxdepth 1 -mindepth 1 -type d -name "*"); do
      if [[ -e "$CLEANUP_DIR/.git" ]]; then
        cd "$CLEANUP_DIR"
        git reset --hard
        git clean -dfx
        cd -
      else
        rm -rf "$CLEANUP_DIR"
      fi
    done
    echo -e "\\033[32;1mnotice: clear work dir(s) done.\\033[39;49;0m"
    exit 0
    ;;
  d)
    BUILD_DOWNLOAD_ONLY=1
    echo -e "\\033[32;1mDownload mode.\\033[39;49;0m"
    ;;
  e)
    BUILD_STAGE_CACHE_FILE="$OPTARG"
    ;;
  h)
    echo "usage: $0 [options] -p=prefix_dir -c -h"
    echo "options:"
    echo "-b [build type]             Release (default), RelWithDebInfo, MinSizeRel, Debug"
    echo "-c                          clean build cache."
    echo "-d                          download only."
    echo "-e                          set cmake cache file for stage 1."
    echo "-h                          help message."
    echo "-j [parallel jobs]          build in parallel using the given number of jobs."
    echo "-i [install targets]        set install targets(stage2-install,stage2-install-distribution,install,install-distribution or other targets)."
    echo "-g [gcc toolchain]          set gcc toolchain."
    echo "-n                          print toolchain version and exit."
    echo "-p [prefix_dir]             set prefix directory."
    echo "-s                          use shared memory to build targets when support."
    exit 0
    ;;
  i)
    BUILD_INSTALL_TARGETS="$OPTARG"
    ;;
  j)
    # the parallel links and their ThinLTO threads are derived from the compile jobs
    if [[ $OPTARG -lt $BUILD_JOBS_MAX_NUMBER ]]; then
      BUILD_JOBS_MAX_NUMBER=$OPTARG
    fi
    ;;
  n)
    echo $LLVM_VERSION
    exit 0
    ;;
  s)
    BUILD_USE_SHM=1
    ;;
  g)
    BUILD_USE_GCC_TOOLCHAIN="$OPTARG"
    ;;
  -)
    break
    ;;
  ?) #当有不认识的选项的时候arg为?
    echo "unkonw argument detected"
    exit 1
    ;;
  esac
done

shift $(($OPTIND - 1))

if [[ -z "$REPOSITORY_MIRROR_URL_GITHUB" ]]; then
  REPOSITORY_MIRROR_URL_GITHUB="https://github.com"
  # REPOSITORY_MIRROR_URL_GITHUB=https://mirrors.tencent.com/github.com
fi

if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
  mkdir -p "$PREFIX_DIR"
  PREFIX_DIR="$(cd "$PREFIX_DIR" && pwd)"
fi

# ======================= 编译器所在的工具链(比如 GCC Installer 编出来的) =======================
# 它的 gcc 默认会搜 <工具链>/include 和 <工具链>/lib，用它编出来的程序会链接到工具链里的库(libstdc++ 等)。
# 装进 $PREFIX_DIR 的东西不去依赖那个目录里的系统库(zlib、lzma 这些系统里也有，版本不一定一样)，只用到工具链独有的库:
#   libiconv   libxml2 静态链接工具链里的 libiconv.a
#   libpython  lldb 链接工具链里那份 python 的 libpython.so，$PREFIX_DIR/lib 里放一个指向它的链接(见下面 Python 那一段)
#   ncurses    见下面 "lldb 用的 ncurses" 那一段
# 工具链的 lib 目录不能整个加进 rpath 或链接搜索路径: 程序运行时加载到的会变成工具链里的版本而不是链接时用的那份。
# 它只进第一阶段和 swig 的 rpath(这两个链接的就是工具链的 libstdc++，第一阶段不安装，swig 会装进 $PREFIX_DIR/bin)。
COMPILER_TOOLCHAIN_LIB_RPATH_FLAGS=""
# -L flags for the one directory holding the toolchain's ncurses
COMPILER_TOOLCHAIN_LIB_SEARCH_FLAGS=""
# curses libraries of the toolchain for lldb (stage 2), as cmake cache arguments
COMPILER_TOOLCHAIN_CURSES_FLAGS=()
# sonames of the toolchain's ncurses libraries, they get links in $PREFIX_DIR/lib
COMPILER_TOOLCHAIN_NCURSES_LIBS=""
COMPILER_TOOLCHAIN_NCURSES_LIB_DIR=""
if [[ "$(uname -s)" == "Linux" && -e "$ORIGIN_COMPILER_PREFIX_DIR/load-gcc-envs.sh" ]]; then
  COMPILER_TOOLCHAIN_LIB_DIRS=""
  for COMPILER_TOOLCHAIN_LIB_DIR in "$ORIGIN_COMPILER_PREFIX_DIR/lib64" "$ORIGIN_COMPILER_PREFIX_DIR/lib"; do
    if [[ -d "$COMPILER_TOOLCHAIN_LIB_DIR" ]]; then
      COMPILER_TOOLCHAIN_LIB_DIRS="${COMPILER_TOOLCHAIN_LIB_DIRS:+$COMPILER_TOOLCHAIN_LIB_DIRS:}$COMPILER_TOOLCHAIN_LIB_DIR"
    fi
  done
  if [[ ! -z "$COMPILER_TOOLCHAIN_LIB_DIRS" ]]; then
    COMPILER_TOOLCHAIN_LIB_RPATH_FLAGS=" -Wl,-rpath=$COMPILER_TOOLCHAIN_LIB_DIRS"
  fi
  for COMPILER_TOOLCHAIN_LIB_DIR in "$ORIGIN_COMPILER_PREFIX_DIR/lib64" "$ORIGIN_COMPILER_PREFIX_DIR/lib"; do
    if [[ -e "$COMPILER_TOOLCHAIN_LIB_DIR/libncurses.so" ]]; then
      COMPILER_TOOLCHAIN_NCURSES_LIB_DIR="$COMPILER_TOOLCHAIN_LIB_DIR"
    fi
  done
  if [[ ! -z "$COMPILER_TOOLCHAIN_NCURSES_LIB_DIR" ]]; then
    COMPILER_TOOLCHAIN_LIB_SEARCH_FLAGS=" -L$COMPILER_TOOLCHAIN_NCURSES_LIB_DIR"
    for COMPILER_TOOLCHAIN_NCURSES_LIB in libncurses.so.6 libtinfo.so.6 libpanel.so.6 libform.so.6; do
      if [[ -e "$COMPILER_TOOLCHAIN_NCURSES_LIB_DIR/$COMPILER_TOOLCHAIN_NCURSES_LIB" ]]; then
        COMPILER_TOOLCHAIN_NCURSES_LIBS="$COMPILER_TOOLCHAIN_NCURSES_LIBS $COMPILER_TOOLCHAIN_NCURSES_LIB"
      fi
    done
    # lldb's FindCursesAndPanel takes these three as given instead of searching (the form library is normally appended
    # to CURSES_LIBRARIES by FindCurses). The header directory is the first one on the default search path of a
    # compiler that has curses.h; the toolchain's ncurses libraries are used with the same headers its own tools get.
    COMPILER_TOOLCHAIN_CURSES_INCLUDE_DIR=""
    for COMPILER_TOOLCHAIN_INCLUDE_DIR in "$ORIGIN_COMPILER_PREFIX_DIR/include" "/usr/local/include" "/usr/include"; do
      if [[ -e "$COMPILER_TOOLCHAIN_INCLUDE_DIR/curses.h" ]]; then
        COMPILER_TOOLCHAIN_CURSES_INCLUDE_DIR="$COMPILER_TOOLCHAIN_INCLUDE_DIR"
        break
      fi
    done
    if [[ ! -z "$COMPILER_TOOLCHAIN_CURSES_INCLUDE_DIR" && -e "$COMPILER_TOOLCHAIN_NCURSES_LIB_DIR/libpanel.so" && -e "$COMPILER_TOOLCHAIN_NCURSES_LIB_DIR/libform.so" ]]; then
      COMPILER_TOOLCHAIN_CURSES_LIBS=""
      for COMPILER_TOOLCHAIN_NCURSES_LIB in libncurses.so libtinfo.so libform.so; do
        COMPILER_TOOLCHAIN_CURSES_LIBS="${COMPILER_TOOLCHAIN_CURSES_LIBS:+$COMPILER_TOOLCHAIN_CURSES_LIBS;}$COMPILER_TOOLCHAIN_NCURSES_LIB_DIR/$COMPILER_TOOLCHAIN_NCURSES_LIB"
      done
      COMPILER_TOOLCHAIN_CURSES_FLAGS=("-DBOOTSTRAP_CURSES_INCLUDE_DIRS=$COMPILER_TOOLCHAIN_CURSES_INCLUDE_DIR"
        "-DBOOTSTRAP_CURSES_LIBRARIES=$COMPILER_TOOLCHAIN_CURSES_LIBS"
        "-DBOOTSTRAP_PANEL_LIBRARIES=$COMPILER_TOOLCHAIN_NCURSES_LIB_DIR/libpanel.so")
    else
      echo -e "\\033[33;1mnotice: the curses headers or the panel/form libraries of $ORIGIN_COMPILER_PREFIX_DIR were not found, lldb links the system's ncurses.\\033[39;49;0m"
      COMPILER_TOOLCHAIN_NCURSES_LIBS=""
    fi
  fi
fi

# ======================= 转到脚本目录 =======================
WORKING_DIR="$PWD"
BUILD_STAGE_CACHE_FILE="$(readlink -f "$BUILD_STAGE_CACHE_FILE")"

which ninja >/dev/null 2>&1
if [[ $? -eq 0 ]]; then
  CMAKE_BUILD_WITH_NINJA="-G Ninja"
else
  which ninja-build >/dev/null 2>&1
  if [ $? -eq 0 ]; then
    CMAKE_BUILD_WITH_NINJA="-G Ninja"
  else
    CMAKE_BUILD_WITH_NINJA=""
  fi
fi

# ======================= 没有 ninja 时用的是 Makefile 生成器, 不能单独限制链接的并发 =======================
if [[ -z "$CMAKE_BUILD_WITH_NINJA" ]]; then
  LINK_JOBS_MAX_NUMBER=$BUILD_JOBS_MAX_NUMBER
fi
if [[ $LINK_JOBS_MAX_NUMBER -gt $BUILD_JOBS_MAX_NUMBER ]]; then
  LINK_JOBS_MAX_NUMBER=$BUILD_JOBS_MAX_NUMBER
fi
THINLTO_JOBS=$(($BUILD_JOBS_MAX_NUMBER / $LINK_JOBS_MAX_NUMBER))
if [[ $THINLTO_JOBS -lt 1 ]]; then
  THINLTO_JOBS=1
fi
BUILD_JOBS_OPTION="-j$BUILD_JOBS_MAX_NUMBER"
echo -e "\\033[32;1mnotice: $(nproc) cpu(s), $(($CHECK_AVAILABLE_MEMORY / 1024)) MB memory available. use $BUILD_JOBS_OPTION to compile, $LINK_JOBS_MAX_NUMBER parallel link(s) with $THINLTO_JOBS ThinLTO thread(s) each.\\033[39;49;0m"

# ======================= 统一的包检查和下载函数 =======================
function check_and_download() {
  PKG_NAME="$1"
  PKG_MATCH_EXPR="$2"
  PKG_URL="$3"

  PKG_VAR_VAL=($(find . -maxdepth 1 -name "$PKG_MATCH_EXPR"))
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
    return 1
  fi

  PKG_VAR_VAL=($(find . -maxdepth 1 -name "$PKG_MATCH_EXPR"))

  if [[ ${#PKG_VAR_VAL} -eq 0 ]]; then
    echo -e "\\033[31;1m$PKG_NAME not found.\\033[39;49;0m"
    return 1
  fi

  echo "${PKG_VAR_VAL[0]}"
}

# ======================= 下载源码压缩包 =======================
# Some hosts answer with a short html error page (e.g. "456 Blocked" from thrysoee.dk, 406 from gitlab.gnome.org), and
# check_and_download only checks that the file exists. So the urls are tried in turn and the tarball is verified before use.
# usage: download_compressed_package <name> <match expr> <output file> <url> [<url>...]
function download_compressed_package() {
  DOWNLOAD_PKG_NAME="$1"
  DOWNLOAD_PKG_MATCH_EXPR="$2"
  DOWNLOAD_PKG_FILE="$3"
  shift 3
  DOWNLOAD_PKG_URLS=("$@")
  if [[ -e "$DOWNLOAD_PKG_FILE" ]] && ! tar -taf "$DOWNLOAD_PKG_FILE" > /dev/null 2>&1; then
    rm -f "$DOWNLOAD_PKG_FILE"
  fi
  for DOWNLOAD_PKG_URL in "${DOWNLOAD_PKG_URLS[@]}"; do
    DOWNLOAD_PKG_PATH="$(check_and_download "$DOWNLOAD_PKG_NAME" "$DOWNLOAD_PKG_MATCH_EXPR" "$DOWNLOAD_PKG_URL" "$DOWNLOAD_PKG_FILE")"
    if [[ $? -eq 0 ]] && tar -taf "$DOWNLOAD_PKG_PATH" > /dev/null 2>&1; then
      echo "$DOWNLOAD_PKG_PATH"
      return 0
    fi
    rm -f "$DOWNLOAD_PKG_PATH"
  done
  echo -e "\\033[31;1mDownload $DOWNLOAD_PKG_NAME ($DOWNLOAD_PKG_FILE) from ${DOWNLOAD_PKG_URLS[*]} failed.\\033[39;49;0m"
  return 1
}

# download_compressed_package, but stops the script when the download failed
function download_compressed_package_or_exit() {
  download_compressed_package "$@"
  if [[ $? -ne 0 ]]; then
    exit 1
  fi
}

# ======================= 检查 Python 的常用扩展模块 =======================
# 用来判断能不能直接用编译器所在工具链自带的 python(GCC Installer 把这些模块依赖的库都一起装好了)，缺了模块就自己编一份。
# _tkinter 依赖图形环境的头文件，_uuid 依赖 util-linux 的开发头文件，这两个不要求。
# usage: python_modules_ok <python> <0|1: yaml 模块是否必需>
function python_modules_ok() {
  local M
  for M in ssl hashlib sqlite3 bz2 lzma ctypes curses curses.panel readline dbm.gnu zlib pyexpat _elementtree decimal; do
    env -i PATH=/usr/bin:/bin "$1" -c "import $M" >/dev/null 2>&1 || return 1
  done
  if [[ "$2" != "0" ]]; then
    env -i PATH=/usr/bin:/bin "$1" -c "import yaml" >/dev/null 2>&1 || return 1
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
    f.write("Wheel-Version: 1.0\nGenerator: installer-bootstrap.sh\nRoot-Is-Purelib: true\nTag: py3-none-any\n")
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

# ======================= 如果是64位系统且没安装32位的开发包，则编译要gcc加上 --disable-multilib 参数, 不生成32位库 =======================
SYS_LONG_BIT=$(getconf LONG_BIT)

# ======================================= 搞起 =======================================
echo -e "\\033[31;1mcheck complete.\\033[39;49;0m"

# ======================= 准备环境, 把库和二进制目录导入，否则编译会找不到库或文件 =======================
echo "WORKING_DIR                 = $WORKING_DIR"
echo "PREFIX_DIR                  = $PREFIX_DIR"
echo "BUILD_STAGE_CACHE_FILE      = $BUILD_STAGE_CACHE_FILE"
echo "CHECK_INFO_SLEEP            = $CHECK_INFO_SLEEP"
echo "SYS_LONG_BIT                = $SYS_LONG_BIT"
echo "PATH                        = $PATH"
echo "CC                          = $CC"
echo "CXX                         = $CXX"
echo "BUILD_USE_LD                = $BUILD_USE_LD"
echo "BOOTSTRAP_BUILD_USE_LD      = $BOOTSTRAP_BUILD_USE_LD"
echo "BUILD_USE_LD_SEARCH_LDFLAGS = $BUILD_USE_LD_SEARCH_LDFLAGS"
echo "BUILD_USE_LD_ALL_LDFLAGS    = $BUILD_USE_LD_ALL_LDFLAGS"

echo -e "\\033[32;1mnotice: now, sleep for $CHECK_INFO_SLEEP seconds.\\033[39;49;0m"
sleep $CHECK_INFO_SLEEP

# ======================= 关闭交换分区，否则就爽死了 =======================
if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then
  swapoff -a || true
fi

# ======================= 统一的包检查和下载函数 =======================
if [[ ! -e "llvm-project-$LLVM_VERSION" ]]; then
  git clone -b "llvmorg-$LLVM_VERSION" --depth 1 "$REPOSITORY_MIRROR_URL_GITHUB/llvm/llvm-project.git" "llvm-project-$LLVM_VERSION"
  for PATCH_FILE in "${LLVM_PATCH_FILES[@]}"; do
    PATCH_FILE_BASENAME="$(basename "$PATCH_FILE")"
    check_and_download "$PATCH_FILE_BASENAME" "$PATCH_FILE_BASENAME" "$PATCH_FILE" "$PATCH_FILE_BASENAME"
    if [[ $? -ne 0 ]]; then
      rm -f "$PATCH_FILE_BASENAME"
      echo -e "\\033[31;1mDownload from $PATCH_FILE failed.\\033[39;49;0m"
      exit 1
    fi
  done
  cd "llvm-project-$LLVM_VERSION"
  git reset --hard
  for PATCH_FILE in "${LLVM_PATCH_FILES[@]}"; do
    PATCH_FILE_BASENAME="$(basename "$PATCH_FILE")"
    git -c "advice.detachedHead=false" -c "init.defaultBranch=main" -c "core.autocrlf=true" apply "../$PATCH_FILE_BASENAME"
  done
  cd ..
fi

if [[ ! -e "llvm-project-$LLVM_VERSION/.git" ]]; then
  echo -e "\\033[31;1mgit clone $REPOSITORY_MIRROR_URL_GITHUB/llvm/llvm-project.git failed.\\033[39;49;0m"
  exit 1
fi

if [[ ! -e "include-what-you-use-$COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION/.git" ]]; then
  if [[ -e "include-what-you-use-$COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION" ]]; then
    rm -rf "include-what-you-use-$COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION"
  fi
  git clone -b "$COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION" --depth 1 "$REPOSITORY_MIRROR_URL_GITHUB/include-what-you-use/include-what-you-use.git" "include-what-you-use-$COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION"
  for PATCH_FILE in "${LLVM_PATCH_FILES[@]}"; do
    PATCH_FILE_BASENAME="$(basename "$PATCH_FILE")"
    check_and_download "$PATCH_FILE_BASENAME" "$PATCH_FILE_BASENAME" "$PATCH_FILE" "$PATCH_FILE_BASENAME"
    if [[ $? -ne 0 ]]; then
      rm -f "$PATCH_FILE_BASENAME"
      echo -e "\\033[31;1mDownload from $PATCH_FILE failed.\\033[39;49;0m"
      exit 1
    fi
  done
fi

if [[ ! -e "llvm-project-$LLVM_VERSION/.git" ]]; then
  echo -e "\\033[31;1mgit clone $REPOSITORY_MIRROR_URL_GITHUB/llvm/llvm-project.git failed.\\033[39;49;0m"
  exit 1
fi

# thrysoee.dk blocks some networks with "456 Blocked", so the mirrors of the same tarball are the fallbacks
download_compressed_package_or_exit "libedit" "libedit-$COMPOMENTS_LIBEDIT_VERSION.tar.gz" "libedit-$COMPOMENTS_LIBEDIT_VERSION.tar.gz" \
  "http://thrysoee.dk/editline/libedit-$COMPOMENTS_LIBEDIT_VERSION.tar.gz" \
  "https://distfiles.macports.org/libedit/libedit-$COMPOMENTS_LIBEDIT_VERSION.tar.gz" \
  "https://deb.debian.org/debian/pool/main/libe/libedit/libedit_3.1-${COMPOMENTS_LIBEDIT_VERSION#*-}.orig.tar.gz"

download_compressed_package_or_exit "libffi" "libffi-$COMPOMENTS_LIBFFI_VERSION.tar.gz" "libffi-$COMPOMENTS_LIBFFI_VERSION.tar.gz" \
  "$REPOSITORY_MIRROR_URL_GITHUB/libffi/libffi/releases/download/v$COMPOMENTS_LIBFFI_VERSION/libffi-$COMPOMENTS_LIBFFI_VERSION.tar.gz"

# gitlab.gnome.org responds 406 with an empty body in some networks, fallback to the github mirror of the same source
download_compressed_package_or_exit "libxml2" "libxml2-$COMPOMENTS_LIBXML2_VERSION.tar.gz" "libxml2-$COMPOMENTS_LIBXML2_VERSION.tar.gz" \
  "https://gitlab.gnome.org/GNOME/libxml2/-/archive/v$COMPOMENTS_LIBXML2_VERSION/libxml2-$COMPOMENTS_LIBXML2_VERSION.tar.gz" \
  "$REPOSITORY_MIRROR_URL_GITHUB/GNOME/libxml2/archive/refs/tags/v$COMPOMENTS_LIBXML2_VERSION.tar.gz"
download_compressed_package_or_exit "pyyaml" "pyyaml-$COMPOMENTS_PYYAML_VERSION.tar.gz" "pyyaml-$COMPOMENTS_PYYAML_VERSION.tar.gz" \
  "$REPOSITORY_MIRROR_URL_GITHUB/yaml/pyyaml/archive/refs/tags/$COMPOMENTS_PYYAML_VERSION.tar.gz"

if [[ ! -e "zlib-$COMPOMENTS_ZLIB_VERSION" ]]; then
  git clone -b "v$COMPOMENTS_ZLIB_VERSION" --depth 1 "$REPOSITORY_MIRROR_URL_GITHUB/madler/zlib.git" "zlib-$COMPOMENTS_ZLIB_VERSION"
fi

PYTHON_PKG=$(download_compressed_package "python" "Python-*.tar.xz" "Python-$COMPOMENTS_PYTHON_VERSION.tar.xz" "https://www.python.org/ftp/python/$COMPOMENTS_PYTHON_VERSION/Python-$COMPOMENTS_PYTHON_VERSION.tar.xz")
if [[ $? -ne 0 ]]; then
  exit 1
fi

if [[ ! -e "swig-$COMPOMENTS_SWIG_VERSION" ]]; then
  git clone -b "$COMPOMENTS_SWIG_VERSION" --depth 1 "$REPOSITORY_MIRROR_URL_GITHUB/swig/swig.git" "swig-$COMPOMENTS_SWIG_VERSION"
  if [[ $? -ne 0 ]]; then
    exit 1
  fi
fi

check_and_download "distribution-stage1.cmake" "distribution-stage1.cmake" "https://raw.githubusercontent.com/owent-utils/bash-shell/main/LLVM%26Clang%20Installer/$LLVM_INSTALLER_VERSION/distribution-stage1.cmake" "distribution-stage1.cmake"
if [[ $? -ne 0 ]]; then
  exit 1
fi

check_and_download "distribution-stage2.cmake" "distribution-stage2.cmake" "https://raw.githubusercontent.com/owent-utils/bash-shell/main/LLVM%26Clang%20Installer/$LLVM_INSTALLER_VERSION/distribution-stage2.cmake" "distribution-stage2.cmake"
if [[ $? -ne 0 ]]; then
  exit 1
fi

if [[ $BUILD_DOWNLOAD_ONLY -ne 0 ]]; then
  echo "Download sources for building LLVM complete."
  exit 0
fi

export LLVM_DIR="$PWD/llvm-project-$LLVM_VERSION"

function cleanup_build_dir() {
  if [[ -e "/dev/shm/build-install-llvm/build_jobs_dir" ]]; then
    rm -rf "/dev/shm/build-install-llvm/build_jobs_dir"
    rm -rf "$LLVM_DIR/build_jobs_dir"
  fi
}

trap cleanup_build_dir EXIT

if [[ ! -z "$BUILD_USE_GCC_TOOLCHAIN" ]]; then
  BUILD_USE_GCC_INSTALL_DIR="$(dirname "$(find "$BUILD_USE_GCC_TOOLCHAIN/lib/gcc" -name crtbegin.o | head -n 1)")"
  BUILD_USE_GCC_TRIPLE="$(basename "$(dirname "$BUILD_USE_GCC_INSTALL_DIR")")"
fi

function build_llvm_toolchain() {
  STAGE_BUILD_EXT_COMPILER_FLAGS=("-DCMAKE_FIND_ROOT_PATH=$PREFIX_DIR"
    "-DCMAKE_PREFIX_PATH=$PREFIX_DIR"
    "-DLLVM_USE_SPLIT_DWARF=ON" "-DBOOTSTRAP_LLVM_USE_SPLIT_DWARF=ON"
    "-DCMAKE_POSITION_INDEPENDENT_CODE=ON" "-DBOOTSTRAP_CMAKE_POSITION_INDEPENDENT_CODE=ON")

  if [[ "x$CFLAGS" == "x" ]]; then
    export CFLAGS="-I$PREFIX_DIR/include"
  else
    export CFLAGS="$CFLAGS -I$PREFIX_DIR/include"
  fi
  if [[ "x$CXXFLAGS" == "x" ]]; then
    export CXXFLAGS="-I$PREFIX_DIR/include"
  else
    export CXXFLAGS="$CXXFLAGS -I$PREFIX_DIR/include"
  fi
  # See https://stackoverflow.com/questions/42344932/how-to-include-correctly-wl-rpath-origin-linker-argument-in-a-makefile
  if [[ "x$LDFLAGS" == "x" ]]; then
    LDFLAGS="-L$PREFIX_DIR/lib -B$PREFIX_DIR/bin"
  else
    LDFLAGS="$LDFLAGS -L$PREFIX_DIR/lib -B$PREFIX_DIR/bin"
  fi
  export LDFLAGS="$LDFLAGS${BUILD_USE_LD_SEARCH_LDFLAGS}"

  echo "======================== Build LLVM with environment ========================"
  echo "PATH                     = $PATH"
  echo "CFLAGS                   = $CFLAGS"
  echo "CXXFLAGS                 = $CXXFLAGS"
  echo "LDFLAGS                  = $LDFLAGS"

  # Try to use the same triple as gcc, so we can find the correct libgcc
  BUILD_TARGET_TRIPLE=$(env LANG=en_US.UTF-8 LANGUAGE=en_US.UTF-8 LC_ALL=en_US.UTF-8 "$CC" -v 2>&1 | grep -i 'Target:' | awk '{print $NF}')
  # clang works with the normalized form of the triple (gcc's "x86_64-linux-gnu" -> "x86_64-unknown-linux-gnu"): it is what
  # `clang -print-target-triple` prints and what the names derived from the triple use, e.g. bin/<triple>.cfg below.
  # Without the same form such names end up being built from a triple the toolchain never reports.
  BUILD_TARGET_TRIPLE_OS='(linux|kfreebsd|freebsd|netbsd|openbsd|darwin|windows|mingw|solaris|illumos|aix|haiku|fuchsia|rtems|nacl|elf)'
  if [[ "$BUILD_TARGET_TRIPLE" =~ ^([^-]+)-${BUILD_TARGET_TRIPLE_OS}([^-]*)-([^-]+)$ ]]; then
    BUILD_TARGET_TRIPLE="${BASH_REMATCH[1]}-unknown-${BASH_REMATCH[2]}${BASH_REMATCH[3]}-${BASH_REMATCH[4]}"
  elif [[ "$BUILD_TARGET_TRIPLE" =~ ^([^-]+)-${BUILD_TARGET_TRIPLE_OS}([^-]*)$ ]]; then
    BUILD_TARGET_TRIPLE="${BASH_REMATCH[1]}-unknown-${BASH_REMATCH[2]}${BASH_REMATCH[3]}"
  fi
  if [[ ! -z "$BUILD_TARGET_TRIPLE" ]]; then
    STAGE_BUILD_EXT_COMPILER_FLAGS=("${STAGE_BUILD_EXT_COMPILER_FLAGS[@]}"
      "-DLLVM_DEFAULT_TARGET_TRIPLE=$BUILD_TARGET_TRIPLE" "-DBOOTSTRAP_LLVM_DEFAULT_TARGET_TRIPLE=$BUILD_TARGET_TRIPLE"
      "-DLLVM_HOST_TRIPLE=$BUILD_TARGET_TRIPLE" "-DBOOTSTRAP_LLVM_HOST_TRIPLE=$BUILD_TARGET_TRIPLE")
  fi

  if [[ ! -z "$BUILD_USE_GCC_TOOLCHAIN" ]]; then
    export CMAKE_CXX_COMPILER_EXTERNAL_TOOLCHAIN=$BUILD_USE_GCC_TOOLCHAIN
    STAGE_BUILD_EXT_COMPILER_FLAGS=("${STAGE_BUILD_EXT_COMPILER_FLAGS[@]}"
      "-DBOOTSTRAP_CMAKE_CXX_FLAGS=--gcc-install-dir=$BUILD_USE_GCC_INSTALL_DIR --gcc-triple=$BUILD_USE_GCC_TRIPLE -Wno-unused-command-line-argument"
      "-DBOOTSTRAP_CMAKE_C_FLAGS=--gcc-install-dir=$BUILD_USE_GCC_INSTALL_DIR --gcc-triple=$BUILD_USE_GCC_TRIPLE -Wno-unused-command-line-argument"
      "-DCMAKE_CXX_COMPILER_EXTERNAL_TOOLCHAIN=$BUILD_USE_GCC_TOOLCHAIN"
      "-DBOOTSTRAP_CMAKE_CXX_COMPILER_EXTERNAL_TOOLCHAIN=$BUILD_USE_GCC_TOOLCHAIN"
    )
    # 替换默认的gcc查找路径，直接改 clang/include/clang/Config/config.h.cmake 文件
    # @see getGCCToolchainDir in <llvm-projects>/clang/lib/Driver/ToolChains/Gnu.cpp
    sed -i.bak -E "s;define[[:space:]]+GCC_INSTALL_PREFIX[[:space:]]+\".*\";define GCC_INSTALL_PREFIX \"$BUILD_USE_GCC_TOOLCHAIN\";g" "$LLVM_DIR/clang/include/clang/Config/config.h.cmake"

    echo "============ Patched GCC_INSTALL_PREFIX in $LLVM_DIR/clang/include/clang/Config/config.h.cmake ============"
    cat "$LLVM_DIR/clang/include/clang/Config/config.h.cmake"
  fi

  if [[ ! -z "$BUILD_USE_LD" ]]; then
    STAGE_BUILD_EXT_COMPILER_FLAGS=("${STAGE_BUILD_EXT_COMPILER_FLAGS[@]}"
      "-DLLVM_USE_LINKER=$BUILD_USE_LD" "-DBOOTSTRAP_LLVM_USE_LINKER=$BOOTSTRAP_BUILD_USE_LD")
  fi

  # lld runs one ThinLTO thread per core in every link of stage 2, several links at the same time would exhaust the
  # memory. So the compile jobs are split between the parallel links (THINLTO_JOBS at the top of the script).
  # -D overrides the value in distribution-stage1.cmake.
  # -fuse-ld=lld is part of the flags because the compiler checks of the stage 2 configure link with the default linker,
  # which may reject the lld specific option.
  if [[ "$(uname -s)" == "Linux" ]]; then
    STAGE_BUILD_EXT_COMPILER_FLAGS=("${STAGE_BUILD_EXT_COMPILER_FLAGS[@]}"
      "-DBOOTSTRAP_CMAKE_SHARED_LINKER_FLAGS=-ldl -lpthread -fuse-ld=lld -Wl,--thinlto-jobs=$THINLTO_JOBS"
      "-DBOOTSTRAP_CMAKE_MODULE_LINKER_FLAGS=-ldl -lpthread -fuse-ld=lld -Wl,--thinlto-jobs=$THINLTO_JOBS"
      "-DBOOTSTRAP_CMAKE_EXE_LINKER_FLAGS=-ldl -lpthread -fuse-ld=lld -Wl,--thinlto-jobs=$THINLTO_JOBS")
  fi

  STAGE_BUILD_EXT_COMPILER_FLAGS=("${STAGE_BUILD_EXT_COMPILER_FLAGS[@]}"
    "-DLLVM_PARALLEL_LINK_JOBS=$LINK_JOBS_MAX_NUMBER" "-DBOOTSTRAP_LLVM_PARALLEL_LINK_JOBS=$LINK_JOBS_MAX_NUMBER"
    "-DLLVM_PARALLEL_COMPILE_JOBS=$BUILD_JOBS_MAX_NUMBER" "-DBOOTSTRAP_LLVM_PARALLEL_COMPILE_JOBS=$BUILD_JOBS_MAX_NUMBER"
  )

  # Ready to build
  cd "$LLVM_DIR"
  if [[ -e "/dev/shm/build-install-llvm/build_jobs_dir" ]]; then
    rm -rf "/dev/shm/build-install-llvm/build_jobs_dir"
  fi
  if [[ -e "$LLVM_DIR/build_jobs_dir" ]]; then
    rm -rf "$LLVM_DIR/build_jobs_dir"
  fi
  CHECK_AVAILABLE_MEMORY=$(cat /proc/meminfo | grep MemAvailable | awk '{print $2}')
  # Use memory disk to build if we have enough memory(16GB)
  if [[ $BUILD_USE_SHM -ne 0 ]] && [[ ! -z "$CHECK_AVAILABLE_MEMORY" ]]; then
    if [[ $CHECK_AVAILABLE_MEMORY -gt 16777216 ]]; then
      mkdir -p "/dev/shm/build-install-llvm/build_jobs_dir"
      ln -s "/dev/shm/build-install-llvm/build_jobs_dir" "$LLVM_DIR/build_jobs_dir"
    fi
  fi
  if [[ ! -e "$LLVM_DIR/build_jobs_dir" ]]; then
    mkdir -p "$LLVM_DIR/build_jobs_dir"
  fi
  cd "$LLVM_DIR/build_jobs_dir"

  PASSTHROUGH_CMAKE_OPTIONS="CMAKE_INSTALL_PREFIX;CMAKE_FIND_ROOT_PATH;CMAKE_PREFIX_PATH;LLVM_PARALLEL_LINK_JOBS;LLVM_PARALLEL_COMPILE_JOBS"
  PASSTHROUGH_CMAKE_OPTIONS="$PASSTHROUGH_CMAKE_OPTIONS;PYTHON_HOME;LLDB_PYTHON_VERSION;LLDB_ENABLE_PYTHON;LLDB_RELOCATABLE_PYTHON;Python3_EXECUTABLE"
  # stage 1 is built by $CC and only runs during this build. The compiler toolchain's lib directory goes into the rpath of
  # its programs through LDFLAGS (cmake reads them at the first configure); the stage 2 configure is run by the build and
  # does not see this environment.
  # COMPILER_TOOLCHAIN_CURSES_FLAGS goes to stage 2 (BOOTSTRAP_ prefix): the curses libraries of the compiler's toolchain
  # for lldb, see "lldb 用的 ncurses" below.
  env LDFLAGS="$LDFLAGS$COMPILER_TOOLCHAIN_LIB_RPATH_FLAGS" cmake "$LLVM_DIR/llvm" $CMAKE_BUILD_WITH_NINJA "-DCMAKE_INSTALL_PREFIX=$PREFIX_DIR" \
    -C "$BUILD_STAGE_CACHE_FILE" "-DCLANG_BOOTSTRAP_PASSTHROUGH=$PASSTHROUGH_CMAKE_OPTIONS" \
    $BUILD_LLVM_PATCHED_OPTION "${STAGE_BUILD_EXT_COMPILER_FLAGS[@]}" ${COMPILER_TOOLCHAIN_CURSES_FLAGS[@]+"${COMPILER_TOOLCHAIN_CURSES_FLAGS[@]}"} "$@"
  if [[ 0 -ne $? ]]; then
    echo -e "\\033[31;1mError: build llvm failed when run cmake.\\033[39;49;0m"
    return 1
  fi

  # 这里会消耗茫茫多内存，所以尝试先开启多进程编译，失败之后降级到单进程
  cmake --build . $BUILD_JOBS_OPTION --config $BUILD_TYPE --target stage2 stage2-distribution ||
    cmake --build . -j2 --config $BUILD_TYPE --target stage2 stage2-distribution ||
    cmake --build . --config $BUILD_TYPE --target stage2 stage2-distribution

  if [[ 0 -ne $? ]]; then
    echo -e "\\033[31;1mError: build llvm failed when run cmake --build .\\033[39;49;0m"
    return 1
  fi

  HAS_SUCCESS_INSTALL=0
  for BUILD_INSTALL_TARGET in $(echo "$BUILD_INSTALL_TARGETS" | tr ',' ' '); do
    cmake --build . --target "$BUILD_INSTALL_TARGET" && HAS_SUCCESS_INSTALL=1
  done
  if [[ 0 -eq $HAS_SUCCESS_INSTALL ]]; then
    echo -e "\\033[31;1mError: build llvm failed when install.\\033[39;49;0m"
    return 1
  fi

  return 0
}

# Build libedit
if [[ -e "libedit-$COMPOMENTS_LIBEDIT_VERSION.tar.gz" ]]; then
  if [[ ! -e "libedit-$COMPOMENTS_LIBEDIT_VERSION-stage-1" ]]; then
    tar -axvf "libedit-$COMPOMENTS_LIBEDIT_VERSION.tar.gz"
    mv -f "libedit-$COMPOMENTS_LIBEDIT_VERSION" "libedit-$COMPOMENTS_LIBEDIT_VERSION-stage-1"
  fi
  tar -axvf "libedit-$COMPOMENTS_LIBEDIT_VERSION.tar.gz"
  cd "libedit-$COMPOMENTS_LIBEDIT_VERSION-stage-1"
  # lldb links the ncurses of the compiler's toolchain (see "lldb 用的 ncurses" below), so does libedit: it must not
  # end up with references to the versioned symbols of the system's ncurses
  env LDFLAGS="${LDFLAGS//\$/\$\$}${COMPILER_TOOLCHAIN_LIB_SEARCH_FLAGS}${BUILD_USE_LD_ALL_LDFLAGS}" ./configure --prefix=$PREFIX_DIR --with-pic=yes
  make $BUILD_JOBS_OPTION || make
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mBuild libedit failed.\\033[39;49;0m"
    exit 1
  fi
  make install
  cd "$WORKING_DIR"
fi

if [[ -e "zlib-$COMPOMENTS_ZLIB_VERSION" ]]; then
  mkdir -p "zlib-$COMPOMENTS_ZLIB_VERSION/build_jobs_dir"
  cd "zlib-$COMPOMENTS_ZLIB_VERSION/build_jobs_dir"
  if [[ -e "CMakeCache.txt" ]]; then
    cmake --build . -- clean || true
  fi
  env LDFLAGS="${LDFLAGS}${BUILD_USE_LD_ALL_LDFLAGS}" cmake .. $CMAKE_BUILD_WITH_NINJA -DCMAKE_POSITION_INDEPENDENT_CODE=YES "-DCMAKE_INSTALL_PREFIX=$PREFIX_DIR"
  cmake --build . $BUILD_JOBS_OPTION || cmake --build .
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mBuild zlib failed.\\033[39;49;0m"
    exit 1
  fi
  cmake --build . -- install
  cd "$WORKING_DIR"
fi

if [[ -e "libffi-$COMPOMENTS_LIBFFI_VERSION.tar.gz" ]]; then
  if [[ ! -e "libffi-$COMPOMENTS_LIBFFI_VERSION" ]]; then
    tar -axvf "libffi-$COMPOMENTS_LIBFFI_VERSION.tar.gz"
  fi
  cd "libffi-$COMPOMENTS_LIBFFI_VERSION"
  make clean || true
  env LDFLAGS="${LDFLAGS//\$/\$\$}${BUILD_USE_LD_ALL_LDFLAGS}" ./configure "--prefix=$PREFIX_DIR" --with-pic=yes
  make $BUILD_JOBS_OPTION || make
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mBuild libffi failed.\\033[39;49;0m"
    exit 1
  fi
  make install
  cd "$WORKING_DIR"
fi

if [[ -e "libxml2-$COMPOMENTS_LIBXML2_VERSION.tar.gz" ]]; then
  if [[ ! -e "libxml2-$COMPOMENTS_LIBXML2_VERSION" ]]; then
    tar -axvf "libxml2-$COMPOMENTS_LIBXML2_VERSION.tar.gz"
  fi
  mkdir -p "libxml2-$COMPOMENTS_LIBXML2_VERSION/build_jobs_dir"
  cd "libxml2-$COMPOMENTS_LIBXML2_VERSION/build_jobs_dir"
  if [[ -e "CMakeCache.txt" ]]; then
    cmake --build . -- clean || true
  fi
  LIBXML2_CMAKE_OPTIONS=("-DCMAKE_POSITION_INDEPENDENT_CODE=YES" "-DCMAKE_INSTALL_PREFIX=$PREFIX_DIR")
  # GCC Installer 的工具链(它的 gcc 默认搜 <工具链>/include 和 <工具链>/lib，比如 <iconv.h> 是 libiconv 的)，cmake 也要能找到那里
  TRY_GCC_HOME="$ORIGIN_COMPILER_PREFIX_DIR"
  if [[ ! -e "$TRY_GCC_HOME/load-gcc-envs.sh" && -e "$PREFIX_DIR/../gcc-latest/load-gcc-envs.sh" ]]; then
    TRY_GCC_HOME="$PREFIX_DIR/../gcc-latest"
  fi
  if [[ ! -e "$TRY_GCC_HOME/load-gcc-envs.sh" ]]; then
    TRY_GCC_HOME="$(dirname "$(dirname "$(which gcc)")")"
  fi
  if [[ ! -z "$TRY_GCC_HOME" && -e "$TRY_GCC_HOME/load-gcc-envs.sh" ]]; then
    LIBXML2_CMAKE_OPTIONS=(${LIBXML2_CMAKE_OPTIONS[@]} "-DCMAKE_FIND_ROOT_PATH=$TRY_GCC_HOME" "-DCMAKE_PREFIX_PATH=$TRY_GCC_HOME")
    # libiconv 只有工具链里有。静态链接进去，装出来的 libxml2.so 就不用在运行时去工具链的目录里找 libiconv.so 了
    # (那个目录里还有 ncurses、zlib 这些系统里也有的库，不能整个加进 rpath，见 COMPILER_TOOLCHAIN_LIB_RPATH_FLAGS)
    if [[ -f "$TRY_GCC_HOME/lib/libiconv.a" && -e "$TRY_GCC_HOME/include/iconv.h" ]]; then
      LIBXML2_CMAKE_OPTIONS=(${LIBXML2_CMAKE_OPTIONS[@]} "-DIconv_LIBRARY=$TRY_GCC_HOME/lib/libiconv.a" "-DIconv_INCLUDE_DIR=$TRY_GCC_HOME/include")
    fi
  fi
  env LDFLAGS="${LDFLAGS}${BUILD_USE_LD_ALL_LDFLAGS}" cmake .. $CMAKE_BUILD_WITH_NINJA ${LIBXML2_CMAKE_OPTIONS[@]}
  cmake --build . $BUILD_JOBS_OPTION || cmake --build .
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mBuild libxml2 failed.\\033[39;49;0m"
    exit 1
  fi
  cmake --build . -- install
  cd "$WORKING_DIR"
fi

if [[ -z "$(find $PREFIX_DIR -name swig)" ]]; then
  cd "swig-$COMPOMENTS_SWIG_VERSION"
  ./autogen.sh
  make clean || true
  # swig links the libstdc++ of the compiler's toolchain and is installed into $PREFIX_DIR/bin, so the toolchain's lib
  # directory belongs on its rpath: it is where swig gets the same libstdc++ at run time
  env LDFLAGS="${LDFLAGS//\$/\$\$}${COMPILER_TOOLCHAIN_LIB_RPATH_FLAGS//\$/\$\$}${BUILD_USE_LD_ALL_LDFLAGS}" ./configure "--prefix=$PREFIX_DIR"
  make $BUILD_JOBS_OPTION || make
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mBuild swig failed.\\033[39;49;0m"
    exit 1
  fi
  make install
  cd "$WORKING_DIR"
fi

# ======================= Python: lldb 的 Python 绑定要用, LLVM libc 生成头文件时还要用它的 yaml 模块 =======================
# 用编译器所在工具链自带的 python(比如 GCC Installer 的，它把 python 依赖的库也一起装好了)，
# 没有的时候才在 $PREFIX_DIR 里编译安装一份(这时能用到的模块取决于系统里有哪些开发库)。
NEED_YAML_MODULE=0
if [[ "x$BUILD_WITH_LIBC" != "x0" ]]; then
  NEED_YAML_MODULE=1
fi
PYTHON_HOME=""
PYTHIN_INCLUDE_DIR=""
if [[ "x$ORIGIN_COMPILER_PREFIX_DIR" != "x/usr" ]] && [[ "x$ORIGIN_COMPILER_PREFIX_DIR" != "x/usr/local" ]] &&
  [[ ! -z "$(find "$ORIGIN_COMPILER_PREFIX_DIR/include" -name Python.h)" ]] && [[ -x "$ORIGIN_COMPILER_PREFIX_DIR/bin/python3" ]]; then
  if python_modules_ok "$ORIGIN_COMPILER_PREFIX_DIR/bin/python3" "$NEED_YAML_MODULE"; then
    PYTHIN_INCLUDE_DIR="$(dirname "$(find "$ORIGIN_COMPILER_PREFIX_DIR/include" -name Python.h | head -n 1)")"
    PYTHON_HOME="$ORIGIN_COMPILER_PREFIX_DIR"
  else
    echo -e "\\033[33;1mnotice: the python of $ORIGIN_COMPILER_PREFIX_DIR lacks modules this toolchain needs (ssl, sqlite3, yaml, ...), building python of our own.\\033[39;49;0m"
  fi
fi
if [[ -z "$PYTHON_HOME" && -x "$PREFIX_DIR/bin/python3" ]] && [[ ! -z "$(find "$PREFIX_DIR/include" -maxdepth 2 -name Python.h)" ]]; then
  PYTHIN_INCLUDE_DIR="$(dirname "$(find "$PREFIX_DIR/include" -maxdepth 2 -name Python.h | head -n 1)")"
  PYTHON_HOME="$PREFIX_DIR"
fi

if [[ -z "$PYTHON_HOME" ]]; then
  # =======================  尝试编译安装python  =======================
  tar -axvf $PYTHON_PKG
  PYTHON_DIR=$(ls -d Python-* | grep -v \.tar.xz)
  cd $PYTHON_DIR
  # 尝试使用gcc构建脚本中构建的openssl
  OPENSSL_INSTALL_DIR=""
  if [[ -e "$(dirname "$ORIGIN_COMPILER_CC")/../internal-packages/lib/libssl.a" ]]; then
    OPENSSL_INSTALL_DIR="$(readlink -f "$(dirname "$ORIGIN_COMPILER_CC")"/../internal-packages)"
    # Add rpath of internal-packages
    export LDFLAGS="$LDFLAGS -Wl,-rpath=\$ORIGIN/../internal-packages/lib64:\$ORIGIN/../internal-packages/lib:$PREFIX_DIR/internal-packages/lib64:$PREFIX_DIR/internal-packages/lib"
  fi
  # --enable-optimizations require gcc 8.1.0 or later
  PYTHON_CONFIGURE_OPTIONS=("--prefix=$PREFIX_DIR" "--enable-optimizations" "--with-ensurepip=install" "--enable-shared" "--enable-pc-files"
    "--with-system-ffi" "--with-pkg-config-libdir=$PREFIX_DIR/lib/pkgconfig")
  if [[ ! -z "$OPENSSL_INSTALL_DIR" ]]; then
    PYTHON_CONFIGURE_OPTIONS=(${PYTHON_CONFIGURE_OPTIONS[@]} "--with-openssl=$OPENSSL_INSTALL_DIR")
  fi
  make clean || true
  env LDFLAGS="${LDFLAGS//\$/\$\$}${BUILD_USE_LD_ALL_LDFLAGS}" ./configure ${PYTHON_CONFIGURE_OPTIONS[@]}
  make $BUILD_JOBS_OPTION || make
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mBuild python failed.\\033[39;49;0m"
    exit 1
  fi
  make install

  PYTHIN_INCLUDE_DIR="$(dirname "$(find "$PREFIX_DIR/include" -maxdepth 2 -name Python.h | head -n 1)")"
  PYTHON_HOME="$PREFIX_DIR"
  cd "$WORKING_DIR"
fi
if [[ ! -z "$PYTHIN_INCLUDE_DIR" ]]; then
  PYTHON_MAJOR_VERSION=$(grep -E 'PY_MAJOR_VERSION[[:space:]]*[0-9]+' "$PYTHIN_INCLUDE_DIR"/*.h | awk '{print $NF}')
  if [[ ! -z "$PYTHON_MAJOR_VERSION" ]]; then
    export BUILD_LLVM_PATCHED_OPTION="$BUILD_LLVM_LLVM_OPTION -DPYTHON_HOME=$PYTHON_HOME -DLLDB_PYTHON_VERSION=$PYTHON_MAJOR_VERSION -DLLDB_ENABLE_PYTHON=ON -DLLDB_RELOCATABLE_PYTHON=1"
  fi
fi
PYTHON_BIN="$PYTHON_HOME/bin/python3"
# lldb 链接的是这个 python 的 libpython.so。装进 $PREFIX_DIR 的东西运行时是靠 rpath 里的 $ORIGIN/../lib 找库的，
# 而 libpython.so 在编译器的工具链里，所以在 $PREFIX_DIR/lib 里放一个指向它的链接(相对路径，两个目录一起挪也还有效)。
if [[ "$PYTHON_HOME" != "$PREFIX_DIR" && "$(uname -s)" == "Linux" ]]; then
  COMPILER_PYTHON_LDLIB="$(env -i PATH=/usr/bin:/bin "$PYTHON_BIN" -c 'import sysconfig; print(sysconfig.get_config_var("LDLIBRARY") or "")' 2>/dev/null)"
  COMPILER_PYTHON_LIBDIR="$(env -i PATH=/usr/bin:/bin "$PYTHON_BIN" -c 'import sysconfig; print(sysconfig.get_config_var("LIBDIR") or "")' 2>/dev/null)"
  COMPILER_PYTHON_LIBSRC="$COMPILER_PYTHON_LIBDIR/$COMPILER_PYTHON_LDLIB"
  if [[ "$COMPILER_PYTHON_LDLIB" == libpython*.so* && -e "$COMPILER_PYTHON_LIBSRC" ]]; then
    # 链接要按 soname 命名，动态加载器找的就是这个名字
    COMPILER_PYTHON_SONAME="$(readelf -d "$COMPILER_PYTHON_LIBSRC" 2>/dev/null | sed -n 's/.* (SONAME).*\[\(.*\)\]$/\1/p')"
    if [[ -z "$COMPILER_PYTHON_SONAME" ]]; then
      COMPILER_PYTHON_SONAME="$(basename "$(readlink -f "$COMPILER_PYTHON_LIBSRC")")"
    fi
    if [[ ! -e "$PREFIX_DIR/lib/$COMPILER_PYTHON_SONAME" ]]; then
      mkdir -p "$PREFIX_DIR/lib"
      ln -sf "$(realpath --relative-to="$PREFIX_DIR/lib" "$COMPILER_PYTHON_LIBSRC")" "$PREFIX_DIR/lib/$COMPILER_PYTHON_SONAME"
    fi
  fi
fi
# LLVM 的构建(lldb 的 Python 绑定)和下面 libc 的构建都用这个 python。直接告诉 cmake 用哪个，不让它按 PATH 自己去找(系统里可能还有别的版本的 python)
export BUILD_LLVM_PATCHED_OPTION="$BUILD_LLVM_PATCHED_OPTION -DPython3_EXECUTABLE=$PYTHON_BIN"

# PyYAML: LLVM libc 的头文件生成器要用。编译器工具链自带的 python 里有就不再装，自己编的 python(或上次运行留下的)里没有才装。
if [[ "$NEED_YAML_MODULE" != "0" ]] && ! env -i PATH=/usr/bin:/bin "$PYTHON_BIN" -c "import yaml" >/dev/null 2>&1; then
  tar -axvf "pyyaml-$COMPOMENTS_PYYAML_VERSION.tar.gz"
  install_pyyaml "$PYTHON_BIN" "$WORKING_DIR/pyyaml-$COMPOMENTS_PYYAML_VERSION"
fi
if ! python_modules_ok "$PYTHON_BIN" 0; then
  echo -e "\\033[33;1mwarning: the python used by this toolchain ($PYTHON_BIN) was built without some modules (see python_modules_ok), they need development packages on the system.\\033[39;49;0m"
fi

# ======================= lldb 用的 ncurses =======================
# 编译器的工具链自带一套 ncurses，它那份 python 一启动就会把其中的 libtinfo/libtinfow 加载进进程(lldb 的 Python 模块是在
# 这个 python 进程里用的)。系统的 ncurses 和工具链的是两个版本，私有符号对不上，同一进程里混用会报
# "undefined symbol: _nc_safe_fopen"；工具链的 ncurses 又没有符号版本，链接了系统 ncurses 的程序加载到它时会报
# "no version information available"。所以 lldb 和 libedit 链接、运行都用工具链里的那套(COMPILER_TOOLCHAIN_CURSES_FLAGS，
# libedit 的 -L)，运行时靠 $PREFIX_DIR/lib 里按 soname 命名的链接找到它们: lldb 和 libedit 的 rpath 里本来就有
# $ORIGIN/../lib 或 $ORIGIN。链接用的是相对路径，两个目录一起挪位置也还有效。
if [[ ! -z "$COMPILER_TOOLCHAIN_NCURSES_LIBS" ]]; then
  mkdir -p "$PREFIX_DIR/lib"
  for COMPILER_TOOLCHAIN_NCURSES_LIB in $COMPILER_TOOLCHAIN_NCURSES_LIBS; do
    if [[ ! -e "$PREFIX_DIR/lib/$COMPILER_TOOLCHAIN_NCURSES_LIB" ]]; then
      ln -sf "$(realpath --relative-to="$PREFIX_DIR/lib" "$COMPILER_TOOLCHAIN_NCURSES_LIB_DIR/$COMPILER_TOOLCHAIN_NCURSES_LIB")" "$PREFIX_DIR/lib/$COMPILER_TOOLCHAIN_NCURSES_LIB"
    fi
  done
fi
build_llvm_toolchain "$@"

if [[ 0 -ne $? ]]; then
  if [ $BUILD_DOWNLOAD_ONLY -eq 0 ]; then
    echo -e "\\033[31;1mError: build llvm failed.\\033[39;49;0m"
    exit 1
  fi
fi

if [[ ! -e "$PREFIX_DIR/bin/clang" ]]; then
  if [ $BUILD_DOWNLOAD_ONLY -eq 0 ]; then
    echo -e "\\033[31;1mError: build llvm failed($PREFIX_DIR/bin/clang not found).\\033[39;49;0m"
    exit 1
  fi
fi

echo -e "\\033[32;1mbuild llvm success.\\033[39;49;0m"

# ======================= clang 的资源目录 =======================
# 是 lib/clang/<主版本号>(比如 lib/clang/23)，以装好的 clang 自己报告的为准
LLVM_CLANG_RESOURCE_DIR="lib/clang/${LLVM_VERSION%%.*}"
LLVM_CLANG_RESOURCE_DIR_PRINTED="$("$PREFIX_DIR/bin/clang" -print-resource-dir 2>/dev/null)"
if [[ "x$LLVM_CLANG_RESOURCE_DIR_PRINTED" == "x$PREFIX_DIR/"* ]]; then
  LLVM_CLANG_RESOURCE_DIR="${LLVM_CLANG_RESOURCE_DIR_PRINTED#"$PREFIX_DIR"/}"
fi
if [[ ! -e "$PREFIX_DIR/$LLVM_CLANG_RESOURCE_DIR/include/stddef.h" ]]; then
  echo -e "\\033[31;1mError: clang's resource headers were not found in $PREFIX_DIR/$LLVM_CLANG_RESOURCE_DIR/include.\\033[39;49;0m"
  exit 1
fi

# ======================= libclc for the SPIR-V target: keep the linked bitcode =======================
# libclc for spirv64 is installed as libclc.spv (for SPIR-V linkers) and libclc.a (the bitcode of every source file).
# clang's spirv64 target can not link either of them with -mlink-builtin-bitcode, it needs the linked bitcode, which is
# only an intermediate of the libclc build. So a copy goes where clang looks the libclc of the other targets up.
LIBCLC_SPIRV_LIB_DIR="$PREFIX_DIR/$LLVM_CLANG_RESOURCE_DIR/lib/spirv64-unknown-unknown"
LIBCLC_SPIRV_LINKED_BC="$LLVM_DIR/build_jobs_dir/tools/clang/stage2-bins/runtimes/runtimes-spirv64-unknown-unknown-bins/libclc/libclc-spirv64-unknown-unknown.linked.bc"
if [[ -f "$LIBCLC_SPIRV_LINKED_BC" && -d "$LIBCLC_SPIRV_LIB_DIR" ]]; then
  cp -f "$LIBCLC_SPIRV_LINKED_BC" "$LIBCLC_SPIRV_LIB_DIR/libclc.bc"
else
  if [[ ! -d "$LIBCLC_SPIRV_LIB_DIR" ]]; then
    echo -e "\\033[33;1mnotice: $LIBCLC_SPIRV_LIB_DIR not found, the libclc of the spirv64 target is not installed.\\033[39;49;0m"
  else
    echo -e "\\033[33;1mnotice: $LIBCLC_SPIRV_LINKED_BC not found, bin/clang can not link the libclc of the spirv64 target with -mlink-builtin-bitcode.\\033[39;49;0m"
  fi
fi

# ======================= LLVM libc =======================
# LLVM 自带的 libc 用刚装好的 clang 编译，装进单独的 sysroot，通过包装器 bin/llvm-libc-clang 来使用。
# 它不能像其它运行库那样装到 lib/<三元组>/ 里: 那个目录在 clang 默认的链接搜索路径上，放进去之后所有程序的 -lc 都会链接到它。
# 步骤照着 <llvm-project>/libc/docs/full_host_build.md 来: libc 要和 compiler-rt 的 builtins、scudo 分配器、crt 文件、
# clang 的资源头文件一起放进 sysroot，再用一个带配置文件的 clang 包装器去用它(只支持 C)。
if [[ "x$BUILD_WITH_LIBC" != "x0" && "$(uname -s)" != "Linux" ]]; then
  echo -e "\\033[33;1mnotice: LLVM libc is only built on Linux, it is skipped.\\033[39;49;0m"
  BUILD_WITH_LIBC=0
fi
if [[ "x$BUILD_WITH_LIBC" != "x0" ]]; then
  LIBC_SYSROOT_DIR="$PREFIX_DIR/llvm-libc-sysroot"
  # 上游用的是 <三元组去掉环境部分>-llvm 这样的目标三元组，比如 x86_64-unknown-linux-llvm
  LIBC_TARGET_TRIPLE="$("$PREFIX_DIR/bin/clang" -print-target-triple 2>/dev/null)"
  LIBC_TARGET_TRIPLE="${LIBC_TARGET_TRIPLE%-*}-llvm"
  LIBC_CLANG_RESOURCE_DIR="$LLVM_CLANG_RESOURCE_DIR"
  rm -rf "$LIBC_SYSROOT_DIR"
  mkdir -p "$LIBC_SYSROOT_DIR/usr/include" "$LIBC_SYSROOT_DIR/usr/lib"
  # 编译 libc 和使用它的程序都要 Linux 内核头文件。Debian 把 <arch>/asm 放在 /usr/include/<机器三元组>/asm 下，
  # 没有 gcc-multilib 时 /usr/include/asm 这个链接不存在，所以直接按解析后的路径复制一份。
  for COPY_INCLUDE_DIR in "linux" "asm-generic" "asm"; do
    COPY_INCLUDE_SRC=""
    if [[ -e "/usr/include/$COPY_INCLUDE_DIR" ]]; then
      COPY_INCLUDE_SRC="/usr/include/$COPY_INCLUDE_DIR"
    elif [[ "$COPY_INCLUDE_DIR" == "asm" && -e "/usr/include/$("$CC" -dumpmachine 2>/dev/null)/asm" ]]; then
      COPY_INCLUDE_SRC="/usr/include/$("$CC" -dumpmachine 2>/dev/null)/asm"
    fi
    if [[ ! -z "$COPY_INCLUDE_SRC" ]]; then
      cp -R -L "$COPY_INCLUDE_SRC" "$LIBC_SYSROOT_DIR/usr/include/"
    else
      echo -e "\\033[33;1mnotice: /usr/include/$COPY_INCLUDE_DIR not found, it is not copied into the libc sysroot.\\033[39;49;0m"
    fi
  done

  if [[ -e "$LLVM_DIR/libc_jobs_dir" ]]; then
    rm -rf "$LLVM_DIR/libc_jobs_dir"
  fi
  mkdir -p "$LLVM_DIR/libc_jobs_dir"
  cd "$LLVM_DIR/libc_jobs_dir"
  # runtimes 目录可以直接作为 cmake 的源码目录，用装好的 clang 构建(standalone runtimes build)
  # 只编 libc 需要的那部分 compiler-rt: builtins、crt 文件和 scudo 分配器
  env CFLAGS="-I$PREFIX_DIR/include" CXXFLAGS="-I$PREFIX_DIR/include" LDFLAGS="-L$PREFIX_DIR/lib" \
    cmake "$LLVM_DIR/runtimes" $CMAKE_BUILD_WITH_NINJA "-DCMAKE_BUILD_TYPE=Release" "-DCMAKE_INSTALL_PREFIX=$LIBC_SYSROOT_DIR/usr" \
    "-DCMAKE_C_COMPILER=$PREFIX_DIR/bin/clang" "-DCMAKE_CXX_COMPILER=$PREFIX_DIR/bin/clang++" "-DCMAKE_ASM_COMPILER=$PREFIX_DIR/bin/clang" \
    "-DCMAKE_PREFIX_PATH=$PREFIX_DIR" "-DCMAKE_FIND_ROOT_PATH=$PREFIX_DIR" "-DPython3_EXECUTABLE=$PYTHON_BIN" \
    -DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=OFF -DLLVM_ENABLE_RUNTIMES="libc;compiler-rt" -DLLVM_INCLUDE_TESTS=OFF \
    -DLLVM_LIBC_FULL_BUILD=ON -DLIBC_INCLUDE_DOCS=OFF "-DLIBC_KERNEL_HEADERS=$LIBC_SYSROOT_DIR/usr/include" \
    -DLLVM_LIBC_INCLUDE_SCUDO=ON -DCOMPILER_RT_BUILD_SCUDO_STANDALONE_WITH_LLVM_LIBC=ON -DCOMPILER_RT_BUILD_GWP_ASAN=OFF \
    -DCOMPILER_RT_SCUDO_STANDALONE_BUILD_SHARED=OFF -DCOMPILER_RT_BUILD_BUILTINS=ON -DCOMPILER_RT_BUILD_CRT=ON \
    -DCOMPILER_RT_BUILD_SANITIZERS=ON "-DCOMPILER_RT_SANITIZERS_TO_BUILD=scudo_standalone" \
    -DCOMPILER_RT_BUILD_XRAY=OFF -DCOMPILER_RT_BUILD_LIBFUZZER=OFF -DCOMPILER_RT_BUILD_PROFILE=OFF -DCOMPILER_RT_BUILD_CTX_PROFILE=OFF \
    -DCOMPILER_RT_BUILD_MEMPROF=OFF -DCOMPILER_RT_BUILD_ORC=OFF
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mError: configure llvm libc failed.\\033[39;49;0m"
    exit 1
  fi
  cmake --build . $BUILD_JOBS_OPTION --target install-libc install-compiler-rt || cmake --build . --target install-libc install-compiler-rt
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mError: build llvm libc failed.\\033[39;49;0m"
    exit 1
  fi
  # libc 是用 clang 的资源头文件(stdarg.h、stddef.h 等)编出来的，sysroot 里也要放一份
  mkdir -p "$LIBC_SYSROOT_DIR/usr/$LIBC_CLANG_RESOURCE_DIR"
  cp -R "$PREFIX_DIR/$LIBC_CLANG_RESOURCE_DIR/include" "$LIBC_SYSROOT_DIR/usr/$LIBC_CLANG_RESOURCE_DIR/"

  # 独立构建的 compiler-rt 装在 usr/lib/linux/ 下(文件名带架构后缀)，clang 则到 <resource dir>/lib/<三元组>/ 里找不带后缀的
  # libclang_rt.builtins.a、clang_rt.crtbegin.o、clang_rt.crtend.o(和第二阶段装进工具链的布局一样)，按它要的名字补上链接
  LIBC_CRT_LIB_DIR="$LIBC_SYSROOT_DIR/usr/lib/linux"
  LIBC_CRT_RESOURCE_LIB_DIR="$LIBC_SYSROOT_DIR/usr/$LIBC_CLANG_RESOURCE_DIR/lib/$LIBC_TARGET_TRIPLE"
  LIBC_TARGET_ARCH="${LIBC_TARGET_TRIPLE%%-*}"
  mkdir -p "$LIBC_CRT_RESOURCE_LIB_DIR"
  LIBC_CRT_LIB_DIR_REL="$(realpath --relative-to="$LIBC_CRT_RESOURCE_LIB_DIR" "$LIBC_CRT_LIB_DIR")"
  for LIBC_CRT_FILE in libclang_rt.builtins.a clang_rt.crtbegin.o clang_rt.crtend.o; do
    LIBC_CRT_SOURCE="${LIBC_CRT_FILE%.*}-$LIBC_TARGET_ARCH.${LIBC_CRT_FILE##*.}"
    if [[ -e "$LIBC_CRT_LIB_DIR/$LIBC_CRT_SOURCE" ]]; then
      ln -sf "$LIBC_CRT_LIB_DIR_REL/$LIBC_CRT_SOURCE" "$LIBC_CRT_RESOURCE_LIB_DIR/$LIBC_CRT_FILE"
    else
      echo -e "\\033[31;1mError: $LIBC_CRT_LIB_DIR/$LIBC_CRT_SOURCE not found, bin/llvm-libc-clang can not link programs with it.\\033[39;49;0m"
      exit 1
    fi
  done
  ln -sf clang "$PREFIX_DIR/bin/llvm-libc-clang"
  echo "--target=$LIBC_TARGET_TRIPLE
--sysroot=$LIBC_SYSROOT_DIR
-resource-dir=$LIBC_SYSROOT_DIR/usr/$LIBC_CLANG_RESOURCE_DIR
--rtlib=compiler-rt
--unwindlib=none
-static" >"$PREFIX_DIR/bin/llvm-libc-clang.cfg"

  # 验证一下: 用包装器编一个 hello world 并运行
  cat >hello.c <<EOF
#include <stdio.h>
#include <stdlib.h>
int main(void) {
  char *name = malloc(64);
  if (name == NULL) {
    return 1;
  }
  sprintf(name, "%s", "$LIBC_TARGET_TRIPLE");
  printf("hello from llvm libc %s %.1f\n", name, 7.0 / 2.0);
  free(name);
  FILE *file = fopen("/proc/self/maps", "r");
  return file == NULL;
}
EOF
  "$PREFIX_DIR/bin/llvm-libc-clang" hello.c -o hello && ./hello
  if [[ $? -ne 0 ]]; then
    echo -e "\\033[31;1mError: the program built with bin/llvm-libc-clang does not run.\\033[39;49;0m"
    exit 1
  fi
  rm -f hello hello.c
  cd "$WORKING_DIR"
  echo -e "\\033[32;1mbuild llvm libc success: $LIBC_SYSROOT_DIR, use $PREFIX_DIR/bin/llvm-libc-clang to build C programs against it.\\033[39;49;0m"
fi

if [[ $BUILD_DOWNLOAD_ONLY -eq 0 ]]; then

  if [[ ! -z "$BUILD_USE_GCC_TOOLCHAIN" ]]; then
    echo "gcc-toolchain: $BUILD_USE_GCC_TOOLCHAIN
gcc-install-dir: $BUILD_USE_GCC_INSTALL_DIR
gcc-triple: $BUILD_USE_GCC_TRIPLE" >"$PREFIX_DIR/llvm.gcc-toolchain.conf"
  fi

  DEP_COMPILER_HOME="$(dirname "$(dirname "$ORIGIN_COMPILER_CXX")")"
  echo "#!/bin/bash

if [[ \"x\$GCC_HOME_DIR\" == \"x\" ]]; then
    GCC_HOME_DIR=\"$DEP_COMPILER_HOME\";
fi
LLVM_HOME_DIR=\"$PREFIX_DIR\"" >"$PREFIX_DIR/load-llvm-envs.sh"
  cd "$PREFIX_DIR"
  LLVM_LD_LIBRARY_PATH=""
  # (the libc sysroot must not be searched for shared libraries: it is a complete C library of its own)
  for DIR_PATH in $(find "." -name "*.so" | grep -v "cpython" | grep -v "llvm-libc-sysroot" | grep -v -E 'python[0-9\.]*/site-packages' | xargs -r dirname | sort -u -r); do
    if [[ -z "$LLVM_LD_LIBRARY_PATH" ]]; then
      LLVM_LD_LIBRARY_PATH="\$LLVM_HOME_DIR/$DIR_PATH"
    else
      LLVM_LD_LIBRARY_PATH="$LLVM_LD_LIBRARY_PATH:\$LLVM_HOME_DIR/$DIR_PATH"
    fi
  done

  echo "LLVM_LD_LIBRARY_PATH=\"$LLVM_LD_LIBRARY_PATH\" ;" >>"$PREFIX_DIR/load-llvm-envs.sh"

  # The lib directories of the compiler's toolchain only go into LD_LIBRARY_PATH when the installed programs really
  # need them. They also hold libraries the system has (ncurses, zlib, ...), and those are not necessarily the ones
  # the programs were linked with (GCC Installer's ncurses has no symbol versions), so putting them on
  # LD_LIBRARY_PATH makes every program linked against the system's ncurses warn on startup.
  # With -g clang uses that toolchain's libstdc++ for -stdlib=libstdc++, so its directory is needed then; otherwise
  # the programs are checked with ldd in a clean environment.
  GCC_HOME_LD_LIBRARY_PATH=""
  GCC_HOME_NEED_LIB_PATH=0
  if [[ ! -z "$BUILD_USE_GCC_TOOLCHAIN" ]]; then
    GCC_HOME_NEED_LIB_PATH=1
  else
    for CHECK_LDD_FILE in "$PREFIX_DIR"/bin/* "$PREFIX_DIR"/lib/*.so*; do
      # (ldd on the scripts in bin/ just reports "not a dynamic executable")
      if [[ -f "$CHECK_LDD_FILE" && ! -L "$CHECK_LDD_FILE" ]] && env -i PATH=/usr/bin:/bin ldd "$CHECK_LDD_FILE" 2>/dev/null | grep -q 'not found'; then
        GCC_HOME_NEED_LIB_PATH=1
        echo -e "\\033[33;1mnotice: $(basename "$CHECK_LDD_FILE") needs libraries outside of $PREFIX_DIR, load-llvm-envs.sh puts the compiler's library directories on LD_LIBRARY_PATH.\\033[39;49;0m"
        break
      fi
    done
  fi
  if [[ $GCC_HOME_NEED_LIB_PATH -ne 0 && "$DEP_COMPILER_HOME" != "$PREFIX_DIR" && "$DEP_COMPILER_HOME" != "/" ]]; then
    for GCC_HOME_LIB_DIR in "$DEP_COMPILER_HOME/lib64" "$DEP_COMPILER_HOME/lib"; do
      if [[ -d "$GCC_HOME_LIB_DIR" ]]; then
        GCC_HOME_LD_LIBRARY_PATH="${GCC_HOME_LD_LIBRARY_PATH:+$GCC_HOME_LD_LIBRARY_PATH:}$GCC_HOME_LIB_DIR"
      fi
    done
  fi
  # lldb 的 Python 模块装在 LLVM 里，python 用的却是编译器工具链的那份(它的 site-packages 在别处)，
  # 所以要把这个目录加进 PYTHONPATH 才能 import lldb
  LLVM_PYTHON_PATH=""
  if [[ "$PYTHON_HOME" != "$PREFIX_DIR" ]]; then
    LLVM_PYTHON_SITE_DIR="$(find "$PREFIX_DIR/lib" -maxdepth 3 -type d -path '*python3.*' -name site-packages 2>/dev/null | head -n 1)"
    if [[ ! -z "$LLVM_PYTHON_SITE_DIR" ]]; then
      LLVM_PYTHON_PATH="\$LLVM_HOME_DIR/${LLVM_PYTHON_SITE_DIR#"$PREFIX_DIR"/}"
    fi
  fi
  echo "GCC_HOME_LD_LIBRARY_PATH=\"$GCC_HOME_LD_LIBRARY_PATH\"
LLVM_PYTHON_PATH=\"$LLVM_PYTHON_PATH\"" >>"$PREFIX_DIR/load-llvm-envs.sh"
  cat "$PREFIX_DIR/load-llvm-envs.sh" >"$PREFIX_DIR/load-llvm-envs-no-default.sh"

  echo '

if [[ "/" != "$GCC_HOME_DIR" ]] && [[ "$LLVM_HOME_DIR" != "$GCC_HOME_DIR" ]]; then
  if [[ ! ( "$PATH" =~ (^|:)"$GCC_HOME_DIR/bin"(:|$) ) ]]; then
    export PATH="$GCC_HOME_DIR/bin:$PATH" ;
  fi

  if [[ ! -z "$GCC_HOME_LD_LIBRARY_PATH" && ! ( "$LD_LIBRARY_PATH" =~ (^|:)"$GCC_HOME_DIR/lib"(:|$) ) ]]; then
    if [[ -z "$LD_LIBRARY_PATH" ]]; then
      export LD_LIBRARY_PATH="$GCC_HOME_LD_LIBRARY_PATH" ;
    else
      export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:$GCC_HOME_LD_LIBRARY_PATH" ;
    fi
  fi
fi

if [[ ! ( "$PATH" =~ (^|:)"$LLVM_HOME_DIR/bin"(:|$) ) ]]; then
  export PATH="$LLVM_HOME_DIR/bin:$LLVM_HOME_DIR/libexec:$PATH" ;
fi

if [[ ! ( "$LD_LIBRARY_PATH" =~ (^|:)"$LLVM_LD_LIBRARY_PATH"(:|$) ) ]]; then
  if [[ -z "$LD_LIBRARY_PATH" ]]; then
    export LD_LIBRARY_PATH="$LLVM_LD_LIBRARY_PATH" ;
  else
    export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:$LLVM_LD_LIBRARY_PATH" ;
  fi
fi

if [[ ! -z "$LLVM_PYTHON_PATH" ]]; then
  if [[ -z "$PYTHONPATH" ]]; then
    export PYTHONPATH="$LLVM_PYTHON_PATH" ;
  else
    export PYTHONPATH="$LLVM_PYTHON_PATH:$PYTHONPATH" ;
  fi
fi

function build_with_llvm_clang() {
  BUILD_USE_GCC_INSTALL_DIR="$(dirname "$(find "$GCC_HOME_DIR/lib/gcc" -name crtbegin.o | head -n 1)")"
  BUILD_USE_GCC_TRIPLE="$(basename "$(dirname "$BUILD_USE_GCC_INSTALL_DIR")")"

  export CC="$LLVM_HOME_DIR/bin/clang" ;
  export CXX="$LLVM_HOME_DIR/bin/clang++" ;
  export AR="$LLVM_HOME_DIR/bin/llvm-ar" ;
  export AS="$LLVM_HOME_DIR/bin/llvm-as" ;
  export RANLIB="$LLVM_HOME_DIR/bin/llvm-ranlib" ;
  export NM="$LLVM_HOME_DIR/bin/llvm-nm" ;
  export STRIP="$LLVM_HOME_DIR/bin/llvm-strip" ;
  export OBJCOPY="$LLVM_HOME_DIR/bin/llvm-objcopy" ;
  export OBJDUMP="$LLVM_HOME_DIR/bin/llvm-objdump" ;
  export READELF="$LLVM_HOME_DIR/bin/llvm-readelf" ;

  # Maybe need add --gcc-install-dir=$BUILD_USE_GCC_INSTALL_DIR --gcc-triple=$BUILD_USE_GCC_TRIPLE to compile options
  "$@"
}
if [[ $# -gt 0 ]]; then
  build_with_llvm_clang "$@"
fi
' >>"$PREFIX_DIR/load-llvm-envs.sh"
  chmod +x "$PREFIX_DIR/load-llvm-envs.sh"

  echo '

if [[ "/" != "$GCC_HOME_DIR" ]] && [[ "$LLVM_HOME_DIR" != "$GCC_HOME_DIR" ]]; then
  if [[ ! ( "$PATH" =~ (^|:)"$GCC_HOME_DIR/bin"(:|$) ) ]]; then
    export PATH="$PATH:$GCC_HOME_DIR/bin" ;
  fi
fi

if [[ ! ( "$PATH" =~ (^|:)"$LLVM_HOME_DIR/bin"(:|$) ) ]]; then
  export PATH="$PATH:$LLVM_HOME_DIR/bin:$LLVM_HOME_DIR/libexec" ;
fi

function build_with_llvm_clang() {
  BUILD_USE_GCC_INSTALL_DIR="$(dirname "$(find "$GCC_HOME_DIR/lib/gcc" -name crtbegin.o | head -n 1)")"
  BUILD_USE_GCC_TRIPLE="$(basename "$(dirname "$BUILD_USE_GCC_INSTALL_DIR")")"

  export CC="$LLVM_HOME_DIR/bin/clang" ;
  export CXX="$LLVM_HOME_DIR/bin/clang++" ;
  export AR="$LLVM_HOME_DIR/bin/llvm-ar" ;
  export AS="$LLVM_HOME_DIR/bin/llvm-as" ;
  export RANLIB="$LLVM_HOME_DIR/bin/llvm-ranlib" ;
  export NM="$LLVM_HOME_DIR/bin/llvm-nm" ;
  export STRIP="$LLVM_HOME_DIR/bin/llvm-strip" ;
  export OBJCOPY="$LLVM_HOME_DIR/bin/llvm-objcopy" ;
  export OBJDUMP="$LLVM_HOME_DIR/bin/llvm-objdump" ;
  export READELF="$LLVM_HOME_DIR/bin/llvm-readelf" ;

  # Maybe need add --gcc-install-dir=$BUILD_USE_GCC_INSTALL_DIR --gcc-triple=$BUILD_USE_GCC_TRIPLE to compile options
  "$@"
}
if [[ $# -gt 0 ]]; then
  build_with_llvm_clang "$@"
fi
' >>"$PREFIX_DIR/load-llvm-envs-no-default.sh"
  chmod +x "$PREFIX_DIR/load-llvm-envs-no-default.sh"

else
  echo -e "\\033[35;1mDownloaded.\\033[39;49;0m"
fi

PAKCAGE_NAME="$(dirname "$PREFIX_DIR")"
PAKCAGE_NAME="${PAKCAGE_NAME//\//-}-llvm-clang-libc++"
if [[ "x${PAKCAGE_NAME:0:1}" == "x-" ]]; then
  PAKCAGE_NAME="${PAKCAGE_NAME:1}"
fi
mkdir -p "$PREFIX_DIR/SPECS"
echo "Name:           $PAKCAGE_NAME
Version:        $LLVM_VERSION
Release:        1%{?dist}
Summary:        llvm-clang-libc++ $LLVM_VERSION
Group:          Development Tools
License:        BSD
URL:            $REPOSITORY_MIRROR_URL_GITHUB/owent-utils/bash-shell/tree/master/LLVM%26Clang%20Installer
BuildRoot:      %_topdir/BUILDROOT
Prefix:         $PREFIX_DIR
# Source0:
# BuildRequires:
Requires:       gcc,make
%description
llvm-clang-libc++ $LLVM_VERSION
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

source "$PREFIX_DIR/load-llvm-envs.sh"

# libomp is a shared library outside the system's library directories. clang and clang++ read <triple>.cfg next to
# themselves, so the runtime directory is put on the rpath of the programs they link, which then run without
# LD_LIBRARY_PATH. (A static libomp is not an option: C programs would fail to link on fmaxl/logbl of libm.)
# bin/llvm-libc-clang is not affected: it reads its own llvm-libc-clang.cfg and that sets the ...-llvm target.
if [[ "$(uname -s)" == "Linux" && "$PREFIX_DIR" != *" "* && -x "$PREFIX_DIR/bin/clang" ]]; then
  LLVM_RUNTIME_TARGET_TRIPLE="$("$PREFIX_DIR/bin/clang" -print-target-triple 2>/dev/null)"
  LLVM_RUNTIME_LIB_DIR="$PREFIX_DIR/lib/$LLVM_RUNTIME_TARGET_TRIPLE"
  if [[ ! -z "$LLVM_RUNTIME_TARGET_TRIPLE" && ! -z "$(find "$LLVM_RUNTIME_LIB_DIR" -maxdepth 1 -name '*.so' 2>/dev/null | head -n 1)" ]]; then
    echo "-Wl,-rpath,$LLVM_RUNTIME_LIB_DIR" >"$PREFIX_DIR/bin/$LLVM_RUNTIME_TARGET_TRIPLE.cfg"
    echo "rpath added to linked programs: $LLVM_RUNTIME_LIB_DIR ($PREFIX_DIR/bin/$LLVM_RUNTIME_TARGET_TRIPLE.cfg)"
  fi
fi
# Build include-what-you-use
if [ $BUILD_DOWNLOAD_ONLY -eq 0 ]; then
  cd "$WORKING_DIR"
  if [[ -e "include-what-you-use-$COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION" ]]; then
    mkdir -p "include-what-you-use-$COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION/build_jobs_dir"

    # GCC_LIBSTDCXX_LIB_PATH=$(find "$GCC_HOME_DIR" -name libstdc++.so | head -n 1)
    LIBCLANG_CPP_PATH=$(find "$PREFIX_DIR" -name libclang-cpp.so | head -n 1)
    SELECT_STDLIB="-stdlib=libstdc++"
    ldd "$LIBCLANG_CPP_PATH" | grep -F 'libstdc++' >/dev/null 2>&1 || SELECT_STDLIB="$(llvm-config --cxxflags)"
    cd "include-what-you-use-$COMPOMENTS_INCLUDE_WHAT_YOU_USE_VERSION/build_jobs_dir"
    env CXXFLAGS="$CXXFLAGS $SELECT_STDLIB" LDFLAGS="$LDFLAGS -L$GCC_HOME_DIR/lib64 -L$GCC_HOME_DIR/lib $(llvm-config --ldflags)" \
      cmake $CMAKE_BUILD_WITH_NINJA .. -DCMAKE_POSITION_INDEPENDENT_CODE=YES "-DCMAKE_FIND_ROOT_PATH=$PREFIX_DIR" \
      "-DCMAKE_PREFIX_PATH=$PREFIX_DIR" "-DCMAKE_C_COMPILER=$PREFIX_DIR/bin/clang" "-DCMAKE_CXX_COMPILER=$PREFIX_DIR/bin/clang++" \
      "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" "-DIWYU_LINK_CLANG_DYLIB=ON"

    cmake --build . $BUILD_JOBS_OPTION || cmake --build .
    if [[ $? -ne 0 ]]; then
      echo -e "\\033[31;1mBuild include-what-you-use failed.\\033[39;49;0m"
      exit 1
    fi
    cmake --install . --prefix "$PREFIX_DIR"

    cd "$WORKING_DIR"
  fi
fi

if [ $BUILD_DOWNLOAD_ONLY -eq 0 ]; then
  LLVM_CONFIG_PATH="$PREFIX_DIR/bin/llvm-config"
  echo -e "\\033[33;1mAddition, run the cmds below to add environment var(s).\\033[39;49;0m"
  echo -e "\\033[31;1mexport PATH=$($LLVM_CONFIG_PATH --bindir):$PATH\\033[39;49;0m"
  echo -e "\\033[33;1mBuild LLVM done.\\033[39;49;0m"
  echo ""
  echo -e "\\033[32;1mSample flags to build exectable file:.\\033[39;49;0m"
  echo -e "\\033[35;1m\tCC=$PREFIX_DIR/bin/clang\\033[39;49;0m"
  echo -e "\\033[35;1m\tCXX=$PREFIX_DIR/bin/clang++\\033[39;49;0m"
  echo -e "\\033[35;1m\tCFLAGS=$($LLVM_CONFIG_PATH --cflags) -std=libc++\\033[39;49;0m"
  if [ ! -z "$(find $($LLVM_CONFIG_PATH --libdir) -name libc++abi.so)" ]; then
    echo -e "\\033[35;1m\tCXXFLAGS=$($LLVM_CONFIG_PATH --cxxflags) -std=libc++\\033[39;49;0m"
    echo -e "\\033[35;1m\tLDFLAGS=$($LLVM_CONFIG_PATH --ldflags) -lc++ -lc++abi\\033[39;49;0m"
  else
    echo -e "\\033[35;1m\tCXXFLAGS=$($LLVM_CONFIG_PATH --cxxflags)\\033[39;49;0m"
    echo -e "\\033[35;1m\tLDFLAGS=$($LLVM_CONFIG_PATH --ldflags)\\033[39;49;0m"
  fi
  echo -e "\\033[35;1m\tMaybe need add --gcc-install-dir=$BUILD_USE_GCC_INSTALL_DIR --gcc-triple=$BUILD_USE_GCC_TRIPLE to compile options\\033[39;49;0m"

  echo "Using:"
  echo "    mkdir -pv \$HOME/rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}"
  echo "    cd $PREFIX_DIR && rpmbuild -bb --target=x86_64 SPECS/rpm.spec"
  echo "to build rpm package."

fi
