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

+ 第二阶段默认开了 ThinLTO，mlir、flang 的大文件单个编译进程就要 3GB 左右的内存。32 核 32GB 内存的机器上实测
  `LLVM_PARALLEL_BUILD_MAX_JOBS=24 LLVM_PARALLEL_LINK_JOBS=1` 时内存峰值 28.7GB(用到约 1GB swap)，完整跑一遍 67 分钟。
  内存不大的机器记得限制并行度，例如:
  > ```bash
  > env LLVM_PARALLEL_BUILD_MAX_JOBS=16 LLVM_PARALLEL_LINK_JOBS=1 CC=/usr/local/gcc-16.2.0/gcc CXX=/usr/local/gcc-16.2.0/g++ nohup ./installer-bootstrap.sh -p $HOME/prebuilt/llvm-23.1 &
  > ```

## NOTICE

1. 现在采用了git拉取[llvm-project][1]仓库，额外编译[libedit][2]、[libffi][6]时使用 `curl` 下载，[libxml2][13] 优先从 `gitlab.gnome.org` 下载，失败时回退到 github 镜像。
   [libedit][2] 的主站 `thrysoee.dk` 会屏蔽一部分网络(返回 `456 Blocked` )，失败时回退到 MacPorts 和 Debian 的源码镜像。
   下载下来的压缩包都会先校验完整性，损坏的会删掉再从下一个地址重新下载
2. WSL2(Debian 13) + gcc 14.2.0 + mold 2.42.1 下测试通过, 本地测试过的编译命令如下

> ```bash
> clang -O0 -g -ggdb -std=c++17 -stdlib=libstdc++ -lstdc++ [源文件...]
> clang++ -O0 -g -ggdb -std=c++17 -stdlib=libstdc++ [源文件...]
> clang -O0 -g -ggdb -std=c++17 -stdlib=libc++ -lc++ -lc++abi -lunwind [源文件...]
> clang -O0 -g -ggdb -std=c++20 -stdlib=libc++ -lc++ -lc++abi -lunwind [源文件...]
> clang++ -O0 -g -ggdb -std=c++17 -lunwind [源文件...]
> clang++ -O0 -g -ggdb -std=c++20 -lunwind [源文件...]
> clang -O2 -fopenmp [C源文件...] *(OpenMP，C++用 `clang++ -O2 -fopenmp`)*
> flang -O2 -fopenmp [Fortran源文件...] *(Fortran，不用 OpenMP 就去掉 `-fopenmp`)*
> clang -Xclang -load -Xclang [插件.so] -Xclang -add-plugin -Xclang [插件名] [源文件...] *(clang插件，在正常编译之外多跑一个插件；要让它完全替换编译动作就把 `-add-plugin` 换成 `-plugin` 。插件本身要用 `-fno-rtti -fno-exceptions` 编译)*
> 其他选项参见: llvm-config --cflags ; llvm-config --cxxflags ; llvm-config --ldflags
> ```

+ 如果使用 `clang -stdlib=libc++` 则需要加上 `-lc++ -lc++abi -lunwind` 的链接选项，或者使用 `clang++  -stdlib=libc++ -lunwind`。我们剥离了对 `libgcc_s` 的依赖，但是需要使用 `libunwind` 代替相关功能。
+ 如果使用 `clang -stdlib=libstdc++` 则需要加上 `-lstdc++` 的链接选项，或使用 `clang++ -stdlib=libstdc++` 。
+ 建议使用 `llvm-config --cflags` , `llvm-config --cxxflags` 和 `llvm-config --ldflags` 来查看需要附加的编译选项。
+ `libc++` 、 `libc++abi` 、 `libunwind` 只有静态库，使用 `-stdlib=libc++` 编译出的程序不依赖动态的 libc++ 运行库。
+ `libomp` 是动态库，在 `$PREFEX_DIR/lib/x86_64-unknown-linux-gnu/` 里。安装脚本会生成 `$PREFEX_DIR/bin/<目标三元组>.cfg` (clang、clang++、flang 都会自动读取，
  `clang --version` 里也会多打印一行 `Configuration file: ...` 指向它)，把运行库目录加进链接出来的程序的 rpath，所以 `-fopenmp` 编译出来的程序不用设 `LD_LIBRARY_PATH` 就能直接运行。
  不想要这个 rpath 的话删掉这个 `.cfg` 文件，然后 `source [安装目录]/load-llvm-envs.sh` (或把 `$PREFEX_DIR/lib/x86_64-unknown-linux-gnu` 加到 `LD_LIBRARY_PATH` )。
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
+ [x] clang 23.1.6 *[支持加载 clang 插件]*
+ [x] compiler-rt 23.1.6
+ [x] clang-tools-extra 23.1.6
+ [x] lldb 23.1.6 *[含 `lldb-server` 、 `lldb-dap` (VS Code 的调试适配器)、 `lldb-mcp` 、头文件和 Intel Features 插件]*
+ [x] lld 23.1.6
+ [x] bolt 23.1.6
+ [x] mlir 23.1.6 *[工具 `mlir-opt` 、 `mlir-tblgen` 、 `mlir-translate` 、 `mlir-reduce` 、 `mlir-lsp-server` 等，以及头文件、静态库、cmake 导出文件和 `mlir-runner` 用到的运行库]*
+ [x] flang 23.1.6 *[Fortran 前端，工具 `flang` 、 `bbc` 、 `tco` 、 `fir-opt` 、 `fir-lsp-server` 等，以及头文件、静态库、cmake 导出文件]*
+ [x] openmp(libomp) 23.1.6 *[动态库 + Fortran 模块文件， `-fopenmp` 可用]*
+ [x] flang-rt 23.1.6 *[flang 的运行库(静态库) + Fortran 模块文件]*
+ [x] polly (静态链接进工具，用 `-polly` 启用，另有 `LLVMPolly.so` )
+ [x] include-what-you-use 0.27
+ [ ] llvm-libgcc: 不能和 compiler-rt、libunwind 同时启用(上游在配置阶段直接报错)。本工具链是用 compiler-rt + libunwind 替代 libgcc 的
+ [ ] libc: 默认的构建( `LLVM_LIBC_FULL_BUILD=OFF` )不是完整的 libc，编译出来也不能替代 glibc。
  本机实测也构建不过: 生成 `libc/hdr/elf_proxy.h` 时要用到 Python 的 `yaml` 模块(PyYAML)，工具链自带的 Python 没有( `No module named 'yaml'` )
+ [ ] libclc: 只支持 OpenCL 的设备三元组( `amdgcn` / `nvptx64` / `spirv32` / `spirv64` )，按宿主机的三元组配置时直接报错
  `Unknown libclc target architecture: x86_64` 。要启用得先把 `LLVM_TARGETS_TO_BUILD` 加上 AMDGPU、NVPTX、SPIR-V 后端
+ [ ] offload(libomptarget): OpenMP/SYCL 的 offload 运行库，本机实测有两个问题:
  1. 按目标构建运行库时只设了 `CMAKE_SYSTEM_NAME` 没设 `CMAKE_SYSTEM_PROCESSOR` ，offload 的 host 插件配置失败( `add_target_library Function invoked with incorrect arguments` )，补上后可以配置；
  2. `offload-tblgen` 链接的是第二阶段按 libc++ 编译的 LLVM 库，而 libc++ 要等运行库构建到后面才生成，实测它先链接了，报一堆 `undefined symbol: std::__2::...` 。
  另外 GPU 插件也用不上(没有 AMDGPU/NVPTX 后端)，所以不启用
+ [ ] libsycl: SYCL 运行库，依赖 offload 里的 `LLVMOffload` (不启用 offload 时配置报错 `The dependency target "LLVMOffload" of target "sycl_object" does not exist` )，所以同样不启用
+ [ ] orc-rt: 独立出来的 ORC JIT 运行库工程(正在从 compiler-rt 里拆出来)。LLVM 23 里 compiler-rt 仍然会构建同一份运行库 `liborc_rt.a` ，
  已经装在 `lib/clang/23/lib/x86_64-unknown-linux-gnu/` 里了。
  单独的 `orc-rt` 工程在 LLVM 23.1.6 里编译不过: `orc-rt/lib/executor/ExecutorProcessInfo.cpp` 漏了 `#include <cerrno>` ，
  用工具链自带的 libc++ 头文件编译时报 `use of undeclared identifier 'errno'` ，要启用得先给源码打补丁

> 注: 所有的库都会被安装在 `$PREFEX_DIR` 里

#### 额外建议

+ 如果增加编译组件，比如已装有gtest要编译lld，使用命令 `./installer-bootstrap.sh -t +debuginfo-tests`

## [`distribution-stage1.cmake`][11] 和 [`distribution-stage2.cmake`][12] 编译选项

[`distribution-stage1.cmake`][11]  基于 [llvm-project][1] 的 [clang/cmake/caches/Fuchsia.cmake][8] 。
[`distribution-stage2.cmake`][12] 基于 [llvm-project][1] 的 [clang/cmake/caches/Fuchsia-stage2.cmake][9] 。

修改的内容如下:

+ All: `set(PACKAGE_VENDOR OWenT CACHE STRING "")`
+ All: `set(LLVM_TARGETS_TO_BUILD Native CACHE STRING "") # X86;ARM;AArch64;RISCV`
+ All: `LLVM_ENABLE_PROJECTS` 增加 `lldb` 和 `flang` ，[`distribution-stage2.cmake`][12] 里还增加了 `mlir`
  > 注意顺序要参考 [llvm/CMakeLists.txt][10] 内的 `LLVM_ALL_PROJECTS`
  >
  > LLVM 23 起 `pstl` 已被移除(并行STL头文件并入了libc++)，所以移除
  >
  > 注意: 自举构建会把第一阶段(stage1)的 `LLVM_ENABLE_PROJECTS` 和 `LLVM_ENABLE_RUNTIMES` 透传给第二阶段，并覆盖 [`distribution-stage2.cmake`][12] 里的同名设置，
  > 所以第二阶段的列表要写在 [`distribution-stage1.cmake`][11] 的 `BOOTSTRAP_LLVM_ENABLE_PROJECTS` 和 `BOOTSTRAP_LLVM_ENABLE_RUNTIMES` 里(和上游的 `clang/cmake/caches/Release.cmake` 一样)。
  > 20.1 里第二阶段的 `mlir` 就是因为这样才没有生效
+ All: `LLVM_ENABLE_RUNTIMES` 为 `compiler-rt`、`libcxx`、`libcxxabi`、`libunwind`、`openmp`、`flang-rt` (上游会按 [llvm/runtimes/CMakeLists.txt][15] 里的 `LLVM_SUPPORTED_RUNTIMES` 自动排序)，
  [`distribution-stage2.cmake`][12] 里宿主机目标的 `RUNTIMES_${target}_LLVM_ENABLE_RUNTIMES` 是同一份列表
  > stage1 自己只构建 `compiler-rt`、`libcxx`、`libcxxabi`、`libunwind` ，够编出第二阶段的 clang 就行
  >
  > 没有启用的运行库(都实际试过): `llvm-libgcc`、`libc`、`libclc`、`offload`、`libsycl`、`orc-rt` ，原因见上面的“默认编译目标”
+ [`distribution-stage2.cmake`][12]: `set(LLVM_RUNTIME_DISTRIBUTION_COMPONENTS "libomp-mod;flang-rt-mod" CACHE STRING "")`
  > openmp 和 flang-rt 的 Fortran 模块文件(`.mod`)是单独的分发组件，不在 `all` 里，不加进来的话不会构建和安装
+ [installer-bootstrap.sh][14]: 安装后生成 `$PREFEX_DIR/bin/<目标三元组>.cfg` ，内容是 `-Wl,-rpath,$PREFEX_DIR/lib/<目标三元组>`
  > libomp 是动态库(上游默认)，工具链又不在系统的库目录里，不加 rpath 的话 `-fopenmp` 编译出的程序运行时会报
  > `libomp.so: cannot open shared object file` 。clang、clang++、flang 都会自动读取可执行文件旁边的 `<三元组>.cfg` ，
  > 它只对链接起作用，编译时不会产生 “argument unused” 告警(实测过 `-c` 、 `-fsyntax-only` 、 `-E` 、 `-static` 、 `-shared` 都没有问题)。
  >
  > 没有把 libomp 编成静态库: 静态的 `libomp.a` 会引用 compiler-rt 的 `__divxc3` ，后者依赖 libm 的 `fmaxl` 、 `logbl` ，
  > 而 C 程序的链接命令里没有 `-lm` ， `clang -fopenmp x.c` 会直接链接失败(C++ 和 Fortran 不受影响)
+ [installer-bootstrap.sh][14]: 传给 LLVM 的目标三元组改成 clang 规范化后的形式(gcc 报的 `x86_64-linux-gnu` → `x86_64-unknown-linux-gnu` )
  > clang 查找运行库用的是规范化后的三元组，flang-rt 却按 `LLVM_DEFAULT_TARGET_TRIPLE` 的原样安装。两边不一致时 flang-rt 的库和
  > Fortran 模块文件装进了 `x86_64-linux-gnu/` 目录，flang 却去 `x86_64-unknown-linux-gnu/` 目录找，结果 `flang` 编译任何程序都报
  > `Source file 'iso_fortran_env.mod' was not found` (20.1 没启用 flang，所以之前没暴露)。
  > 规范化之后 clang 照样能找到系统的 gcc (它会按多个三元组去找)， `-stdlib=libstdc++` 不受影响
+ All: `LLVM_ENABLE_LTO` 由全量 LTO 改为 `Thin` (ThinLTO)，上游自己的发布版(带 mlir 和 flang)用的也是 ThinLTO
  > 全量 LTO 链接 mlir/flang 的工具时基本是单线程的，又慢又占内存(本机测试光链接 clang 一个就要 15 分钟以上)。
  > ThinLTO 会用上所有的核，但 lld 在每次链接里默认按核数开线程，多个链接同时跑会把内存吃光，
  > 所以 [installer-bootstrap.sh][14] 里按 `并行编译作业数 / 并行链接数` 给第二阶段的链接加了 `-Wl,--thinlto-jobs` (同时显式写上 `-fuse-ld=lld` ，因为配置阶段的编译器检查用的是默认链接器，不一定认识这个 lld 专属的选项)。
  > 想改回全量 LTO: 把 [`distribution-stage1.cmake`][11] 的 `BOOTSTRAP_LLVM_ENABLE_LTO` 和 [`distribution-stage2.cmake`][12] 的 `LLVM_ENABLE_LTO` 改成 `ON` (20.1 就是 `ON` )
+ [`distribution-stage2.cmake`][12]: 移除 `set(CLANG_PLUGIN_SUPPORT OFF CACHE STRING "")` (来自 Fuchsia)，保持默认开启，clang 可以加载插件
+ [`distribution-stage1.cmake`][11]: 原来的 `LLVM_LLVM_INCLUDE_TESTS` 是写错的变量名(没有这个变量)，所以两个阶段的测试一直在构建。
  改为 `LLVM_INCLUDE_TESTS` 和 `BOOTSTRAP_LLVM_INCLUDE_TESTS` 都为 `OFF`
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
    + LLVM 21 之后新增的工具: `llvm-cas` 、 `llvm-cgdata` 、 `llvm-ctxprof-util` 、 `clang-nvlink-wrapper` 、 `clang-installapi` 、
      `clang-ssaf-analyzer` 、 `clang-ssaf-format` 、 `clang-ssaf-linker`
    + mlir 的工具( [`distribution-stage2.cmake`][12] 里按 `LLVM_ENABLE_PROJECTS` 里有没有 `mlir` 判断): `mlir-opt` 、 `mlir-tblgen` 、 `mlir-translate` 、
      `mlir-reduce` 、 `mlir-lsp-server` 、 `mlir-pdll-lsp-server` 、 `mlir-query` 、 `mlir-rewrite` 、 `mlir-runner` 等
    + flang 的工具(同样按 `LLVM_ENABLE_PROJECTS` 里有没有 `flang` 判断): `flang` 、 `bbc` 、 `tco` 、 `fir-opt` 、 `fir-lsp-server` 、 `f18-parse-demo`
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
    > # add_mlir_tool(...) in <llvm-project>/mlir , 完整列表见文件
    > list(FIND LLVM_ENABLE_PROJECTS "mlir" __MLIR_index)
    > if(${__MLIR_index} GREATER -1)
    >   list(APPEND LLVM_TOOLCHAIN_TOOLS_SELECT mlir-opt mlir-tblgen mlir-translate mlir-reduce ...)
    > endif()
    > # add_flang_tool(...) in <llvm-project>/flang , 完整列表见文件
    > list(FIND LLVM_ENABLE_PROJECTS "flang" __FLANG_index)
    > if(${__FLANG_index} GREATER -1)
    >   list(APPEND LLVM_TOOLCHAIN_TOOLS_SELECT flang bbc tco fir-opt fir-lsp-server f18-parse-demo)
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
  >     Remarks
  >     # lldb tools and headers
  >     lldb-dap
  >     lldb-argdumper
  >     lldb-mcp
  >     lldb-headers
  >     lldbIntelFeatures
  >     # mlir development files and the runtime libraries used by mlir-runner
  >     mlir-headers
  >     mlir-libraries
  >     mlir-cmake-exports
  >     mlir_runner_utils
  >     mlir_c_runner_utils
  >     mlir_async_runtime
  >     mlir_float16_utils
  >     mlir_apfloat_wrappers
  >     # flang development files and the ISO_Fortran_binding.h header
  >     flang-headers
  >     flang-libraries
  >     flang-cmake-exports
  >     flang-fortran-binding)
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

+ 2026-11-27
  + 启用 mlir 、flang 、openmp(libomp) 、flang-rt: 第二阶段的组件列表改写到 `BOOTSTRAP_LLVM_ENABLE_PROJECTS` / `BOOTSTRAP_LLVM_ENABLE_RUNTIMES`
    (之前会被第一阶段的列表透传覆盖，mlir 一直没生效)； `LLVM_RUNTIME_DISTRIBUTION_COMPONENTS` 加入 `libomp-mod` 、 `flang-rt-mod` (Fortran 模块文件)
  + `-fopenmp` 编译出的程序不用设 `LD_LIBRARY_PATH` 就能运行: 安装脚本生成 `$PREFEX_DIR/bin/<目标三元组>.cfg` ，给链接出来的程序加上运行库目录的 rpath (见“编译选项”一节)
  + 修复 flang 编不了程序: 传给 LLVM 的目标三元组改成 clang 规范化后的形式(gcc 报的 `x86_64-linux-gnu` → `x86_64-unknown-linux-gnu` )，
    之前 flang-rt 和 Fortran 模块文件的安装目录跟 flang 查找的目录对不上
  + 逐个试了没有启用的运行库并记录原因: llvm-libgcc、libc、libclc、offload、libsycl、orc-rt (见“默认编译目标”)
  + clang 插件支持: 移除 `CLANG_PLUGIN_SUPPORT OFF`
  + lldb 增加 `lldb-dap` (VS Code 的调试适配器)、 `lldb-argdumper` 、 `lldb-mcp` 、 `lldb-headers` 、 `lldbIntelFeatures` ；
    mlir 和 flang 增加头文件、静态库、cmake 导出文件和 mlir 的运行库；工具列表增加 LLVM 21 之后的新工具以及 mlir、flang 的工具
  + 修正 `LLVM_LLVM_INCLUDE_TESTS` 的变量名笔误(应为 `LLVM_INCLUDE_TESTS` )，之前两个阶段的测试一直都在构建
  + 第二阶段的 LTO 由全量 LTO 改为 ThinLTO，并在 installer-bootstrap.sh 里限制每次链接的 ThinLTO 线程数
  + libedit 下载增加 MacPorts 和 Debian 的源码镜像回退(thrysoee.dk 对一部分网络返回 `456 Blocked` )；
    所有源码压缩包下载后都校验完整性(libedit、libffi、libxml2、Python)，Python 下载失败时直接退出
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
[14]: installer-bootstrap.sh
[15]: https://github.com/llvm/llvm-project/blob/main/llvm/runtimes/CMakeLists.txt
