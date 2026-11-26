# Linux 编译安装 LLVM + Clang 23.1

**注意: 使用 `./installer-bootstrap.sh` 前请先将文件Copy到外层，确保路径上没有特殊字符和空格。**
> 某些第三方组件的构建脚本适配不是很好，特殊字符和空格会导致编译不过。

LLVM + Clang 23.1 发布啦，本脚本在之前LLVM + Clang 20.1 的构建脚本的基础上修改而来。

如果在一些比较老的系统上，自带的gcc版本过低（比如CentOS 7）.可以先用 https://github.com/owent-utils/bash-shell/tree/master/GCC%20Installer/gcc-16 编译出新版gcc，再用这个gcc来编译llvm+clang工具链。

## 编译脚本使用示例

```bash
sudo -b env CC=/usr/local/gcc-16.2.0/gcc CXX=/usr/local/gcc-16.2.0/g++ nohup ./installer-bootstrap.sh
sudo chmod 777 nohup.out && tail -f nohup.out;

# 或者不需要root权限
env CC=/usr/local/gcc-16.2.0/gcc CXX=/usr/local/gcc-16.2.0/g++ nohup ./installer-bootstrap.sh -p $HOME/prebuilt/llvm-23.1 &
tail -f nohup.out;
```

## NOTICE

1. 现在采用了git拉取[llvm-project][1]仓库，额外编译[libedit][2]、[libffi][6]时使用 `curl` 下载，[libxml2][13] 优先从 `gitlab.gnome.org` 下载，失败时回退到 github 镜像
2. WSL2(Debian 13) + gcc 14.2.0 + mold 2.42.1 下测试通过, 本地测试过的编译命令如下

> ```bash
> clang -O0 -g -ggdb -std=c++17 -stdlib=libstdc++ -lstdc++ [源文件...]
> clang++ -O0 -g -ggdb -std=c++17 -stdlib=libstdc++ [源文件...]
> clang -O0 -g -ggdb -std=c++17 -stdlib=libc++ -lc++ -lc++abi -lunwind [源文件...]
> clang -O0 -g -ggdb -std=c++20 -stdlib=libc++ -lc++ -lc++abi -lunwind [源文件...]
> clang++ -O0 -g -ggdb -std=c++17 -lunwind [源文件...]
> clang++ -O0 -g -ggdb -std=c++20 -lunwind [源文件...]
> 其他选项参见: llvm-config --cflags ; llvm-config --cxxflags ; llvm-config --ldflags
> ```

+ 如果使用 `clang -stdlib=libc++` 则需要加上 `-lc++ -lc++abi -lunwind` 的链接选项，或者使用 `clang++  -stdlib=libc++ -lunwind`。我们剥离了对 `libgcc_s` 的依赖，但是需要使用 `libunwind` 代替相关功能。
+ 如果使用 `clang -stdlib=libstdc++` 则需要加上 `-lstdc++` 的链接选项，或使用 `clang++ -stdlib=libstdc++` 。
+ 建议使用 `llvm-config --cflags` , `llvm-config --cxxflags` 和 `llvm-config --ldflags` 来查看需要附加的编译选项。
+ `libc++` 、 `libc++abi` 、 `libunwind` 只有静态库，使用 `-stdlib=libc++` 编译出的程序不依赖动态的 libc++ 运行库。
+ 在Python中使用 `import lldb` 前需要先 `source [安装目录]/load-llvm-envs.sh` (或把 `$PREFEX_DIR/lib` 加到 `LD_LIBRARY_PATH` )。lldb的Python模块是 `liblldb.so` 的符号链接，它自带的rpath在 `site-packages` 下找不到工具链里的依赖库。

## 发行注记

+ llvm : https://github.com/llvm/llvm-project/releases/tag/llvmorg-23.1.6

## 编译安装 LLVM + Clang 23.1

### 准备环境及依赖项

1. cmake 3.20 or higher
2. ninja *[非必须，检测到时优先使用]*
3. Python 3 or higher
4. **python-devel/python-dev(lldb依赖项)**
5. **swig(lldb依赖项，本脚本会从git编译swig，需要bison)**
6. **libxml2-devel(lldb依赖项)**
7. **ncurses-devel(lldb依赖项)**
8. GCC 7.4 or higher
9. binutils 2.20.1 or higher
10. openssl
11. git *[LLVM 23 起，[`distribution-stage2.cmake`][12] 开启的 `LLVM_USE_INTEL_JITEVENTS` 会在第二阶段配置时从 `https://github.com/intel/ittapi.git` 克隆源码，需要能访问 GitHub]*

### 测试环境

#### 系统

WSL2(Debian 13)

#### 系统库

详情参见 [llvm官网](http://llvm.org/)

#### 编译的依赖项

+ [x] libc++ 23.1.6 *[仅静态库，ABI版本2]*
+ [x] libc++abi 23.1.6 *[仅静态库]*
+ [x] libunwind 23.1.6 *[仅静态库]*
+ [x] [libedit][2] 20260512-3.1
+ [x] [Python][3] 3.15.2
+ [x] [swig][4] v4.5.1
+ [x] [zlib][5] 1.4
+ [x] [libffi][6] 3.8.2
+ [x] [libxml2][13] 2.15.4

#### 默认编译目标

+ [x] llvm 23.1.6
+ [x] clang 23.1.6
+ [x] compiler-rt 23.1.6
+ [x] clang-tools-extra 23.1.6
+ [x] lldb 23.1.6
+ [x] lld 23.1.6
+ [x] bolt 23.1.6
+ [ ] libc: 提示不支持
+ [ ] libclc: LLVM 23 起变为只支持 OpenCL 设备三元组(如 `spirv64-unknown-unknown` )的 runtime，无法再按宿主机的默认三元组构建，已移除
+ [ ] mlir: 自举构建会把第一阶段(stage1)的 `LLVM_ENABLE_PROJECTS` 透传给第二阶段并覆盖后者的设置，其中不含 mlir，所以不会构建(20.1 也是如此)
+ [ ] openmp: 未启用(不在 `LLVM_ENABLE_RUNTIMES` 中)， `-fopenmp` 不可用
+ [x] polly (静态链接进工具，用 `-polly` 启用，另有 `LLVMPolly.so` )
+ [x] include-what-you-use 0.27

> 注: 所有的库都会被安装在 `$PREFEX_DIR` 里

#### 额外建议

+ 如果增加编译组件，比如已装有gtest要编译lld，使用命令 `./installer-bootstrap.sh -t +debuginfo-tests`

## [`distribution-stage1.cmake`][11] 和 [`distribution-stage2.cmake`][12] 编译选项

[`distribution-stage1.cmake`][11]  基于 [llvm-project][1] 的 [clang/cmake/caches/Fuchsia.cmake][8] 。
[`distribution-stage2.cmake`][12] 基于 [llvm-project][1] 的 [clang/cmake/caches/Fuchsia-stage2.cmake][9] 。

修改的内容如下:

+ All: `set(PACKAGE_VENDOR OWenT CACHE STRING "")`
+ All: `set(LLVM_TARGETS_TO_BUILD Native CACHE STRING "") # X86;ARM;AArch64;RISCV`
+ All: `LLVM_ENABLE_PROJECTS` 增加 `lldb` ，[`distribution-stage2.cmake`][12] 里还增加了 `mlir`
  > 注意顺序要参考 [llvm/CMakeLists.txt][10] 内的 `LLVM_ALL_PROJECTS`
  >
  > LLVM 23 起 `pstl` 已被移除(并行STL头文件并入了libc++)，`libclc` 变成了只支持 OpenCL 设备三元组(如 `spirv64-unknown-unknown` )的 runtime，
  > 无法再按宿主机的默认三元组构建(放在 `LLVM_ENABLE_PROJECTS` 里会直接报错)，所以两者都已移除
  >
  > 注意: 自举构建会把第一阶段(stage1)的 `LLVM_ENABLE_PROJECTS` 和 `LLVM_ENABLE_RUNTIMES` 原样透传给第二阶段，
  > 实际生效的是 [`distribution-stage1.cmake`][11] 里的列表，[`distribution-stage2.cmake`][12] 里的 `mlir` 不会生效
+ All: 保留 `LIBCXX_ABI_VERSION 2`(与上游一致，libc++ 使用 `__2` ABI命名空间)，并且不构建 `libc++`、`libc++abi`、`libunwind` 的动态库
+ ~[`distribution-stage2.cmake`][12]: `set(LLVM_INSTALL_TOOLCHAIN_ONLY OFF CACHE BOOL "")` ，我们需要开发包~
+ [`distribution-stage1.cmake`][11] 的 `BOOTSTRAP_CMAKE_SYSTEM_NAME` 内和 [`distribution-stage2.cmake`][12]
  + `*LIBCXXABI_INSTALL_LIBRARY` 改为 `ON`
  + `*LIBUNWIND_INSTALL_LIBRARY` 改为 `ON`
+ [`distribution-stage1.cmake`][11]: `CLANG_BOOTSTRAP_CMAKE_ARGS` 改为
  >
  > ```cmake
  > if(STAGE2_CACHE_FILE)
  >   set(CLANG_BOOTSTRAP_CMAKE_ARGS -C ${STAGE2_CACHE_FILE} CACHE STRING "")
  > else()
  >   set(CLANG_BOOTSTRAP_CMAKE_ARGS -C ${CMAKE_CURRENT_LIST_DIR}/distribution-stage2.cmake CACHE STRING "")
  > endif()
  > ```
  >
+ [`distribution-stage2.cmake`][12]: `foreach(target ${LINUX_SCAN_TARGETS})` 后的 `if(LINUX_${target}_SYSROOT)` 改为 `if(LINUX_${target}_SYSROOT OR target STREQUAL "${LINUX_NATIVE_TARGET}")` ，并在前面插入适配脚本
  >
  > ```cmake
  > # Intel JIT API support
  > if(CMAKE_HOST_SYSTEM_NAME MATCHES "Linux|Windows")
  >   set(LLVM_USE_INTEL_JITEVENTS ON CACHE BOOL "")
  > endif()
  > # Cross compiling
  > if("${LLVM_TARGETS_TO_BUILD}" MATCHES "Native|X86" AND NOT LINUX_NATIVE_TARGET)
  >   if(CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux")
  >     if(LLVM_DEFAULT_TARGET_TRIPLE)
  >       set(LINUX_NATIVE_TARGET ${LLVM_DEFAULT_TARGET_TRIPLE})
  >     else()
  >       cmake_host_system_information(RESULT LINUX_NATIVE_IS_64BIT QUERY IS_64BIT)
  >       if(CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "x86_64" OR ("${CMAKE_HOST_SYSTEM_PROCESSOR}" STREQUAL ""
  >                                                           AND LINUX_NATIVE_IS_64BIT))
  >         set(LINUX_NATIVE_TARGET x86_64-unknown-linux-gnu)
  >       elseif(CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "i386|i686|x86" OR "${CMAKE_HOST_SYSTEM_PROCESSOR}" STREQUAL "")
  >         set(LINUX_NATIVE_TARGET i386-unknown-linux-gnu)
  >       endif()
  >     endif()
  >   endif()
  > endif()
  > message("Stage2: CMAKE_HOST_SYSTEM_NAME=${CMAKE_HOST_SYSTEM_NAME}")
  > message("Stage2: CMAKE_HOST_SYSTEM_PROCESSOR=${CMAKE_HOST_SYSTEM_PROCESSOR}")
  > message("Stage2: CMAKE_HOST_SYSTEM_VERSION=${CMAKE_HOST_SYSTEM_VERSION}")
  > message("Stage2: LLVM_TARGETS_TO_BUILD=${LLVM_TARGETS_TO_BUILD}")
  > message("Stage2: LINUX_NATIVE_IS_64BIT=${LINUX_NATIVE_IS_64BIT}")
  > message("Stage2: LINUX_NATIVE_TARGET=${LINUX_NATIVE_TARGET}")
  > ```
  >
+ [`distribution-stage2.cmake`][12]: `LLVM_TOOLCHAIN_TOOLS` 改名为 `LLVM_TOOLCHAIN_TOOLS_SELECT`, 增加注释 `# See <llvm-project>/llvm/test/CMakeLists.txt`
  + 移除:
    + `${LLVM_DRIVER_TARGET}`
    + opt-viewer (移到下面的 `LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS` 里)
  + 增加:
    + scan-build
    + scan-view
    + `llc` 、 `lli` 、 `llvm-config` 、 `opt` 、 `sanstats` 、 `llvm-cxxdump` 、 `llvm-debuginfo-analyzer` 等常用的llvm工具(完整列表见文件)
  + 最后添加
    >
    > ```cmake
    > if(CMAKE_HOST_SYSTEM_NAME MATCHES "Linux|Windows")
    >   list(APPEND LLVM_TOOLCHAIN_TOOLS_SELECT llvm-jitlink llvm-jitlistener)
    > endif()
    > list(FIND LLVM_ENABLE_PROJECTS "polly" __POLLY_index)
    > if(${__POLLY_index} GREATER -1)
    >   list(APPEND LLVM_TOOLCHAIN_TOOLS_SELECT LLVMPolly PollyISL)
    > endif()
    > set(LLVM_TOOLCHAIN_TOOLS ${LLVM_TOOLCHAIN_TOOLS_SELECT} CACHE STRING "")
    > ```
    >
+ [`distribution-stage2.cmake`][12]: `LLVM_DISTRIBUTION_COMPONENTS` 增加 `${LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS}` ，
  其中的 `amdgpu-arch` 、 `nvptx-arch` 改为 `offload-arch` (上游把这两个工具合并成了 `offload-arch` ，旧名字是它的遗留符号链接，
  随 `offload-arch` 组件一起安装，自身不再有 install 目标，保留在列表里会让配置阶段直接报错)
  >
  > ```cmake
  > set(LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS
  >     # add_lldb_library(...) in <llvm-project>/lldb
  >     liblldb
  >     # add_lldb_tool(...) in <llvm-project>/lldb
  >     lldb
  >     lldb-server
  >     lldb-instr
  >     libclang-headers
  >     libclang-python-bindings
  >     libclang
  >     # add_clang_tool(xxx) in <llvm-project>/clang and <llvm-project>/clang-tools-extra
  >     clang-change-namespace
  >     clang-check
  >     clang-extdef-mapping
  >     clang-sycl-linker
  >     find-all-symbols
  >     diagtool
  >     modularize
  >     pp-trace
  >     opt-viewer
  >     # unwind, cxx, cxxabi are already included in runtimes From <llvm-project>/clang/cmake/caches/Apple-stage2.cmake
  >     Remarks)
  > #[[
  > # From <llvm-project>/clang/cmake/caches/MultiDistributionExample.cmake . These targets are development targets, and
  > # them will only available when LLVM_INSTALL_TOOLCHAIN_ONLY=OFF
  > ]]
  > if(NOT LLVM_INSTALL_TOOLCHAIN_ONLY)
  >   list(
  >     APPEND
  >     LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS
  >     # llvm
  >     cmake-exports
  >     llvm-headers
  >     llvm-libraries
  >     llvm-c-test
  >     # clang
  >     clang-cmake-exports
  >     clang-headers
  >     clang-libraries)
  > endif()
  > 
  > #[[
  > # clang-cpp is a development library, and linking it will cost a lot memory.It will only available when
  > # LLVM_INSTALL_TOOLCHAIN_ONLY=OFF
  > if(TARGET clang-cpp)
  >   list(APPEND LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS clang-cpp)
  > endif()
  > ]]
  > 
  > if(NOT WIN32)
  >   list(APPEND LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS lldb-python-scripts)
  > endif()
  > 
  > if(TARGET LLVMgold)
  >   list(APPEND LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS LLVMgold)
  > endif()
  > 
  > if(TARGET llvm-go)
  >   list(APPEND LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS llvm-go)
  > endif()
  > 
  > if(TARGET LTO)
  >   list(APPEND LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS LTO)
  > endif()
  > 
  > set(LLVM_DISTRIBUTION_COMPONENTS
  >     clang
  >     lld
  >     # amdgpu-arch and nvptx-arch are legacy symlinks of offload-arch and are installed with it
  >     offload-arch
  >     clang-apply-replacements
  >     clang-doc
  >     clang-format
  >     clang-tblgen
  >     clang-offload-packager
  >     clang-offload-bundler
  >     clang-reorder-fields
  >     clang-move
  >     clang-query
  >     clang-include-cleaner
  >     clang-linker-wrapper
  >     clang-resource-headers
  >     clang-include-fixer
  >     clang-refactor
  >     clang-scan-deps
  >     clang-tidy
  >     clangd
  >     # ============ Additional tools begin ============
  >     ${LLVM_DISTRIBUTION_ADDTIONAL_COMPONENTS}
  >     # ============ Additional tools end ============
  >     builtins
  >     runtimes
  >     ${LLVM_TOOLCHAIN_TOOLS}
  >     CACHE STRING "")
  > ```

## 参考文献

1. [llvm官网][7]
2. [llvm-project][1]

## History

+ 2026-11-26    Created
  + llvm -> 23.1.6
  + python -> 3.15.2
  + swig -> v4.5.1
  + libedit -> 20260512-3.1
  + zlib -> 1.4
  + libffi -> 3.8.2
  + libxml2 -> 2.15.4
  + include-what-you-use -> 0.27
  + 适配 LLVM 23: 移除 `pstl` 、 `libclc` 和 `CLANG_ENABLE_ARCMT` ，移除已被上游删除的 `bugpoint` ，分发组件 `amdgpu-arch` 、 `nvptx-arch` 改为 `offload-arch`
  + libxml2 下载增加 github 镜像回退和压缩包校验
  + 修正文档: 编译目标列表按实际安装的内容填写(openmp、mlir 未启用，polly 会构建)，cmake选项说明与文件内容对齐

[1]: https://github.com/llvm/llvm-project.git
[2]: http://thrysoee.dk/editline/
[3]: https://www.python.org/
[4]: https://github.com/swig/swig.git
[5]: https://www.zlib.net/
[6]: https://sourceware.org/libffi/
[7]: http://llvm.org/
[8]: https://github.com/llvm/llvm-project/blob/main/clang/cmake/caches/Fuchsia.cmake
[9]: https://github.com/llvm/llvm-project/blob/main/clang/cmake/caches/Fuchsia-stage2.cmake
[10]: https://github.com/llvm/llvm-project/blob/main/llvm/CMakeLists.txt
[11]: distribution-stage1.cmake
[12]: distribution-stage2.cmake
[13]: https://gitlab.gnome.org/GNOME/libxml2
