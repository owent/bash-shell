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

+ 编译并发数由脚本按当前的 CPU 和可用内存自动决定，日志开头会打印 `notice: N cpu(s), M MB memory available. use -jX to compile, L parallel link(s) with T ThinLTO thread(s) each.`
  > 编译作业数不超过 CPU 核心数，也不超过可用内存能支撑的作业数(先留出 2048 MB，剩下的按每个作业 1280 MB 估算)。
  > 第二阶段默认开了 ThinLTO，mlir 的大文件单个编译进程就要 3GB 左右的内存；lld 在每次链接里还会按核数开线程，多个链接同时跑会把内存吃光，
  > 所以并行链接数默认是编译作业数的 1/16(至少 1 个)，ThinLTO 线程数平均分给各个链接。32 核 32GB 内存的机器上自动得到 22 个编译作业、1 个并行链接(22 个 ThinLTO 线程)。
  > 想再限制并行度可以用 `-j` 选项，或者环境变量: `LLVM_PARALLEL_BUILD_MAX_JOBS`(编译作业数的上限)、`LLVM_PARALLEL_LINK_JOBS`(并行链接数)、
  > `LLVM_PARALLEL_LINK_MAX_JOBS`(自动算出的并行链接数的上限)、`LLVM_PARALLEL_JOB_MEMORY_MB`(每个作业的内存估算，0 表示不按内存限制)、
  > `LLVM_PARALLEL_RESERVED_MEMORY_MB`(留给系统和其他程序的内存)，例如:
  > ```bash
  > env LLVM_PARALLEL_BUILD_MAX_JOBS=16 LLVM_PARALLEL_LINK_JOBS=1 CC=/usr/local/gcc-16.2.0/gcc CXX=/usr/local/gcc-16.2.0/g++ nohup ./installer-bootstrap.sh -p $HOME/prebuilt/llvm-23.1 &
  > ```

## NOTICE

1. 现在采用了git拉取[llvm-project][1]仓库，额外编译[libedit][2]、[libffi][6]时使用 `curl` 下载，[libxml2][13] 优先从 `gitlab.gnome.org` 下载，失败时回退到 github 镜像。
   [libedit][2] 的主站 `thrysoee.dk` 会屏蔽一部分网络(返回 `456 Blocked` )，失败时回退到 MacPorts 和 Debian 的源码镜像。
   下载下来的压缩包都会先校验完整性，损坏的会删掉再从下一个地址重新下载
2. WSL2(Debian 13) 下测试通过。这一版用 GCC Installer/gcc-16 编出来的 gcc 16.2.0 当编译器(就是下面示例的用法)从头完整跑过一遍，
   32 核 32GB 内存的机器上脚本自动定为 22 个编译作业、1 个并行链接，完整跑一遍约 62 分钟，内存峰值约 20GB；用系统自带的 gcc 14.2.0 跑过依赖库和兜底 python
   那一段(上一版用它完整跑过)。装完后逐项检查了工具链(187 项: 干净环境、`source load-llvm-envs.sh` 之后、以及在它那份 python 的进程里 `import lldb` 三种场景)。
   下面这些编译命令都在编出来的工具链上实测过:

> ```bash
> clang -O0 -g -ggdb -std=c++17 -stdlib=libstdc++ -lstdc++ [源文件...]
> clang++ -O0 -g -ggdb -std=c++17 -stdlib=libstdc++ [源文件...]
> clang -O0 -g -ggdb -std=c++17 -stdlib=libc++ -lc++ -lc++abi -lunwind [源文件...]
> clang -O0 -g -ggdb -std=c++20 -stdlib=libc++ -lc++ -lc++abi -lunwind [源文件...]
> clang++ -O0 -g -ggdb -std=c++17 -lunwind [源文件...]
> clang++ -O0 -g -ggdb -std=c++20 -lunwind [源文件...]
> clang -O2 -fopenmp [C源文件...] *(OpenMP，C++用 `clang++ -O2 -fopenmp`)*
> clang -Xclang -load -Xclang [插件.so] -Xclang -add-plugin -Xclang [插件名] [源文件...] *(clang插件，在正常编译之外多跑一个插件；要让它完全替换编译动作就把 `-add-plugin` 换成 `-plugin` 。插件本身要用 `-fno-rtti -fno-exceptions` 编译)*
> 其他选项参见: llvm-config --cflags ; llvm-config --cxxflags ; llvm-config --ldflags
> ```

+ 如果使用 `clang -stdlib=libc++` 则需要加上 `-lc++ -lc++abi -lunwind` 的链接选项，或者使用 `clang++  -stdlib=libc++ -lunwind`。我们剥离了对 `libgcc_s` 的依赖，但是需要使用 `libunwind` 代替相关功能。
+ 如果使用 `clang -stdlib=libstdc++` 则需要加上 `-lstdc++` 的链接选项，或使用 `clang++ -stdlib=libstdc++` 。
+ 建议使用 `llvm-config --cflags` , `llvm-config --cxxflags` 和 `llvm-config --ldflags` 来查看需要附加的编译选项。
+ clang-tidy 23 的默认检查项只有 `clang-diagnostic-*` ，只启用它时 clang-tidy 会直接报 `Error: no checks enabled.` 退出(实测)，要显式写 `--checks`
  (比如 `--checks=-*,bugprone-*` ，或者只想看编译器告警时加 `--allow-no-checks` )。
+ `libc++` 、 `libc++abi` 、 `libunwind` 只有静态库，使用 `-stdlib=libc++` 编译出的程序不依赖动态的 libc++ 运行库。
+ `libomp` 是动态库，在 `$PREFIX_DIR/lib/x86_64-unknown-linux-gnu/` 里。安装脚本会生成 `$PREFIX_DIR/bin/<目标三元组>.cfg` (clang、clang++ 都会自动读取，
  `clang --version` 里也会多打印一行 `Configuration file: ...` 指向它)，把运行库目录加进链接出来的程序的 rpath，所以 `-fopenmp` 编译出来的程序不用设 `LD_LIBRARY_PATH` 就能直接运行。
  不想要这个 rpath 的话删掉这个 `.cfg` 文件，然后 `source [安装目录]/load-llvm-envs.sh` (或把 `$PREFIX_DIR/lib/x86_64-unknown-linux-gnu` 加到 `LD_LIBRARY_PATH` )。
  libarcher 和 libompd 没有编: 它们是要动态链接 libc++ 的共享库，而这个工具链的 libc++ 只有静态库，编出来也加载不了。
+ 在Python中使用 `import lldb` 前需要先 `source [安装目录]/load-llvm-envs.sh` : 它把 `$PREFIX_DIR/lib` 加到 `LD_LIBRARY_PATH` (lldb的Python模块是 `liblldb.so` 的符号链接，
  它自带的rpath在 `site-packages` 下找不到工具链里的依赖库)，并把装着 lldb 模块的 `lib/python3.15/site-packages` 加到 `PYTHONPATH` (python 用的是编译器工具链的那份，
  它自己的 `site-packages` 在别处)。
+ `load-llvm-envs.sh` 只在装出来的程序确实需要时才把编译器工具链的 `lib` 目录加进 `LD_LIBRARY_PATH` (默认不会加)。那个目录里还有 ncurses、zlib 这些系统里也有的库，
  GCC Installer 的 ncurses 又没有符号版本，加进去之后 lldb 这类程序每次启动都会报 `no version information available`。
+ **lldb 和编译器工具链的 python**: lldb 的 Python 模块可以用那份 python 来 `import` ，但有一样东西必须跟 python 保持一致: ncurses。
  那份 python 一启动就加载了工具链里的 `libtinfo` ，而系统的 ncurses 和工具链的是两个版本(私有符号对不上)，同一进程里混用会报
  `undefined symbol: _nc_safe_fopen` 。所以 lldb 和它用的 libedit 链接、运行都用工具链里的 ncurses: 构建时把 lldb 的 curses 库显式指向工具链，
  运行时靠 `$PREFIX_DIR/lib` 里 `libncurses.so.6` 、 `libtinfo.so.6` 、 `libpanel.so.6` 、 `libform.so.6` 这几个指向工具链的相对链接
  (lldb 和 libedit 的 rpath 里本来就有 `$ORIGIN/../lib` 或 `$ORIGIN` )。`$PREFIX_DIR/lib/libpython3.15.so.1.0` 也是这样一个链接，
  所以这份工具链里的 lldb 依赖编译它的 GCC 工具链还在原来的相对位置上。
+ **Python**: 用编译器所在工具链自带的 python(比如 [GCC Installer/gcc-16](../../GCC%20Installer/gcc-16) 编出来的，它把 python 依赖的库也一起装好了)。
  脚本会检查这个 python 的 `ssl` 、 `sqlite3` 、 `curses` 、 `readline` 、 `dbm.gnu` 等模块齐不齐，齐的话直接用；不齐或者编译器没带 python 时才在 `$PREFIX_DIR` 里编一份，
  这时能用到的模块取决于系统里有哪些开发库。lldb 的 Python 绑定链接的是这份 python 的 `libpython.so` ，脚本在 `$PREFIX_DIR/lib` 里放了一个指向它的链接(相对路径)，
  lldb 靠自己的 rpath 就能找到它。
  LLVM libc 的头文件生成器要用 PyYAML 的 `yaml` 模块，用的 python 里没有时脚本会把它按纯 Python 包装进去。
+ **GPU / SPIR-V**: 第二阶段带上了 AMDGPU、NVPTX、SPIR-V 三个后端，可以把设备代码编译成 GPU 的目标代码( `llc -mtriple=amdgcn-amd-amdhsa -mcpu=gfx906` 、
  `llc -mtriple=nvptx64-nvidia-cuda -mcpu=sm_70` 、 `llc -mtriple=spirv64-unknown-unknown` 都能用)。libclc 按设备装在 `lib/clang/23/lib/<三元组>/` 下:
  AMD、NVIDIA 目标是 `libclc.bc` ；SPIR-V 目标是 `libclc.spv` (给 SPIR-V 的链接工具用)、 `libclc.a` (各个源文件的 bitcode)和脚本另存的一份 `libclc.bc` 。
  clang 只在 AMD 的 `amdgcn-amd-amdhsa-llvm` 目标上自动链接 libclc，别的目标要自己带上(路径相对于 `$PREFIX_DIR` ):
  > ```bash
  > clang -x cl --target=amdgcn-amd-amdhsa-llvm -mcpu=gfx906 -c [OpenCL内核...] -o [.co]     *(AMD GCN 的目标文件，自动链接 libclc)*
  > clang -x cl --target=amdgcn-amd-amdhsa -mcpu=gfx906 --libclc-lib= -c [OpenCL内核...] -o [.co]     *(AMD GCN，三元组用常见写法时要加 `--libclc-lib=` ，否则 clang 会去找 ROCm 的设备库)*
  > clang -x cl --target=nvptx64-nvidia-cuda -march=sm_70 -Xclang -mlink-builtin-bitcode -Xclang lib/clang/23/lib/nvptx64-nvidia-cuda/libclc.bc -S [OpenCL内核...] -o [.ptx]     *(NVIDIA PTX；架构用 `-march=` ； `-c` 会去调 NVIDIA 的 `ptxas` ，没有它就用 `-S` 输出 PTX 文本)*
  > clang -x cl --target=spirv64 -Xclang -mlink-builtin-bitcode -Xclang lib/clang/23/lib/spirv64-unknown-unknown/libclc.bc -c [OpenCL内核...] -o [.spv]     *(SPIR-V 二进制)*
  > ```
+ **LLVM libc**: 装在独立的 sysroot `$PREFIX_DIR/llvm-libc-sysroot/` 里，用 `$PREFIX_DIR/bin/llvm-libc-clang` 来编译: 它是 clang 的包装器，旁边的 `llvm-libc-clang.cfg`
  指定了 sysroot、目标三元组( `x86_64-unknown-linux-llvm` )和静态链接，目前只能编 C 程序。它没有像其他运行库那样装进 `lib/<目标三元组>/` : 那个目录在 clang 默认的
  链接搜索路径上，放进去之后所有程序的 `-lc` 都会链接到它。普通的 `clang` 不受影响，链接的还是系统的 libc。
  > ```bash
  > llvm-libc-clang -O2 [C源文件...] -o [程序]     *(静态链接，编出来的程序不依赖系统的 libc)*
  > ```
  > 做法和上游的 [full_host_build.md](https://github.com/llvm/llvm-project/blob/main/libc/docs/full_host_build.md) 一样: libc 和 compiler-rt 的 builtins、scudo 分配器、crt 文件、
  > clang 的资源头文件一起放进 sysroot。需要 Linux 内核的头文件(脚本会把 `/usr/include/linux` 、 `asm-generic` 、 `asm` 复制进 sysroot)。
  > 不想编 libc 的话设 `BUILD_WITH_LIBC=0` 。

## 发行注记

+ llvm : https://github.com/llvm/llvm-project/releases/tag/llvmorg-23.1.6

## 编译安装 LLVM + Clang 23.1

### 准备环境及依赖项

1. cmake 3.20 or higher
2. ninja *[非必须，检测到时优先使用]*
3. Python 3 or higher *[优先用编译器所在工具链自带的(比如 GCC Installer/gcc-16 编出来的)；没有的时候脚本会自己编一份]*
4. **python-devel/python-dev(lldb依赖项)** *[编译器的工具链里已经有带头文件的 python 时不需要]*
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
+ [x] [Python][3] 3.15.2 *[用编译器所在工具链自带的(比如 GCC Installer/gcc-16 的)，没有的时候才在这里编译]*
+ [x] [PyYAML][16] 6.0.4 *[LLVM libc 的头文件生成器要用它的 yaml 模块；用的那个 python 里没有时，按纯 Python 包装进去]*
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
+ [x] openmp(libomp) 23.1.6 *[动态库， `-fopenmp` 可用；没有编 libarcher 和 libompd，它们要动态链接 libc++，而这里的 libc++ 只有静态库]*
+ [x] polly (静态链接进工具，用 `-polly` 启用，另有 `LLVMPolly.so` )
+ [x] include-what-you-use 0.27
+ [x] libclc 23.1.6: OpenCL 的运行库，按设备三元组各编一份: AMDGCN( `amdgcn-amd-amdhsa-llvm` 和 `amdgcn-amd-amdhsa` )、NVIDIA( `nvptx64-nvidia-cuda` )、
  SPIR-V( `spirv64-unknown-unknown` )，装在 `lib/clang/23/lib/<三元组>/` 下(AMD、NVIDIA 是 `libclc.bc` ，SPIR-V 是 `libclc.spv` 和 `libclc.a` )。
  为此第二阶段加上了 AMDGPU、NVPTX、SPIR-V 三个后端(SPIR-V 目标用的是 LLVM 自带的 SPIR-V 后端，不需要外部的 `llvm-spirv` )。
  怎么用它见上面 NOTICE 里的 **GPU / SPIR-V**
+ [x] libc 23.1.6: 完整模式( `LLVM_LIBC_FULL_BUILD=ON` )的 `libc.a` 、 `libm.a` 、 `libmvec.a` 和启动文件，和 compiler-rt 的 builtins、scudo 分配器、clang 的资源头文件一起
  装进独立的 sysroot `$PREFIX_DIR/llvm-libc-sysroot/` ，通过包装器 `$PREFIX_DIR/bin/llvm-libc-clang` 使用(见下面“LLVM libc”)
+ [ ] llvm-libgcc: 不能和 compiler-rt、libunwind 同时启用(上游在配置阶段直接报错)。本工具链是用 compiler-rt + libunwind 替代 libgcc 的
+ [ ] offload(libomptarget): OpenMP 的 offload 运行库，本机实测有两个问题:
  1. 按目标构建运行库时只设了 `CMAKE_SYSTEM_NAME` 没设 `CMAKE_SYSTEM_PROCESSOR` ，offload 的 host 插件配置失败( `add_target_library Function invoked with incorrect arguments` )，补上后可以配置；
  2. `offload-tblgen` 链接的是第二阶段按 libc++ 编译的 LLVM 库，而 libc++ 要等运行库构建到后面才生成，实测它先链接了，报一堆 `undefined symbol: std::__2::...` 。
  所以没有启用(AMDGPU、NVPTX 后端是为了编译 GPU 代码和 libclc 才加上的)
+ [ ] libsycl: SYCL 运行库，依赖 offload 里的 `LLVMOffload` (不启用 offload 时配置报错 `The dependency target "LLVMOffload" of target "sycl_object" does not exist` )，所以同样不启用
+ [ ] orc-rt: 独立出来的 ORC JIT 运行库工程(正在从 compiler-rt 里拆出来)。LLVM 23 里 compiler-rt 仍然会构建同一份运行库 `liborc_rt.a` ，
  已经装在 `lib/clang/23/lib/x86_64-unknown-linux-gnu/` 里了。
  单独的 `orc-rt` 工程在 LLVM 23.1.6 里编译不过: `orc-rt/lib/executor/ExecutorProcessInfo.cpp` 漏了 `#include <cerrno>` ，
  用工具链自带的 libc++ 头文件编译时报 `use of undeclared identifier 'errno'` ，要启用得先给源码打补丁

> 注: 所有的库都会被安装在 `$PREFIX_DIR` 里

#### 额外建议

+ 如果增加编译组件，比如已装有gtest要编译lld，使用命令 `./installer-bootstrap.sh -t +debuginfo-tests`

## [`distribution-stage1.cmake`][11] 和 [`distribution-stage2.cmake`][12] 编译选项

[`distribution-stage1.cmake`][11]  基于 [llvm-project][1] 的 [clang/cmake/caches/Fuchsia.cmake][8] 。
[`distribution-stage2.cmake`][12] 基于 [llvm-project][1] 的 [clang/cmake/caches/Fuchsia-stage2.cmake][9] 。

修改的内容如下:

+ All: `set(PACKAGE_VENDOR OWenT CACHE STRING "")`
+ [`distribution-stage2.cmake`][12]: `set(LLVM_TARGETS_TO_BUILD "Native;AMDGPU;NVPTX;SPIRV" CACHE STRING "") # X86;ARM;AArch64;RISCV`
  > AMDGPU、NVPTX、SPIR-V 三个后端用来把设备代码编译成 GPU 的目标代码，编 libclc 也要用。
  > 第一阶段(stage1)只负责编出第二阶段用的 clang，所以 [`distribution-stage1.cmake`][11] 里只有 `Native`
+ All: `LLVM_ENABLE_PROJECTS` 为 `bolt;clang;clang-tools-extra;lld;lldb;mlir;llvm;polly`
  > 注意顺序要参考 [llvm/CMakeLists.txt][10] 内的 `LLVM_ALL_PROJECTS`
  >
  > LLVM 23 起 `pstl` 已被移除(并行STL头文件并入了libc++)，所以移除
  >
  > 本工具链面向 C/C++，没有启用 Fortran 前端 `flang`
  >
  > 注意: 自举构建会把第一阶段(stage1)的 `LLVM_ENABLE_PROJECTS` 和 `LLVM_ENABLE_RUNTIMES` 透传给第二阶段，并覆盖 [`distribution-stage2.cmake`][12] 里的同名设置，
  > 所以第二阶段的列表要写在 [`distribution-stage1.cmake`][11] 的 `BOOTSTRAP_LLVM_ENABLE_PROJECTS` 和 `BOOTSTRAP_LLVM_ENABLE_RUNTIMES` 里(和上游的 `clang/cmake/caches/Release.cmake` 一样)。
  > 20.1 里第二阶段的 `mlir` 就是因为这样才没有生效
+ All: `LLVM_ENABLE_RUNTIMES` 为 `compiler-rt`、`libcxx`、`libcxxabi`、`libunwind`、`openmp` (上游会按 [llvm/runtimes/CMakeLists.txt][15] 里的 `LLVM_SUPPORTED_RUNTIMES` 自动排序)，
  [`distribution-stage2.cmake`][12] 里宿主机目标的 `RUNTIMES_${target}_LLVM_ENABLE_RUNTIMES` 是同一份列表
  > stage1 自己只构建 `compiler-rt`、`libcxx`、`libcxxabi`、`libunwind` ，够编出第二阶段的 clang 就行
  >
  > `libc` 和 `libclc` 都不在这两个列表里。libc 由 [installer-bootstrap.sh][14] 在 LLVM 装好之后单独构建进 sysroot (见下面)。
  > libclc 只接受设备的三元组(按宿主机的三元组配置会报 `Unknown libclc target architecture: x86_64` )，而 `LLVM_ENABLE_RUNTIMES` 会原样传给每个目标，
  > 所以在 [`distribution-stage2.cmake`][12] 里给 AMD( `amdgcn-amd-amdhsa-llvm` 和 `amdgcn-amd-amdhsa` )、NVIDIA( `nvptx64-nvidia-cuda` )、
  > SPIR-V( `spirv64-unknown-unknown` )各加了一个运行库目标: 加进 `RUNTIME_TARGETS` ，再设 `RUNTIMES_<三元组>_LLVM_ENABLE_RUNTIMES` 为 `libclc`
  > (SPIR-V 目标还要 `RUNTIMES_spirv64-unknown-unknown_LIBCLC_USE_SPIRV_BACKEND ON` )。运行库按三元组装在 `lib/clang/23/lib/<三元组>/` 下，正好是 clang 找 libclc 的地方
  >
  > 这几个三元组同时也加进了 `LLVM_BUILTIN_TARGETS` : 只要显式设置了 `LLVM_BUILTIN_TARGETS` ， `llvm/runtimes/CMakeLists.txt` 就会让每个运行库目标
  > 依赖同名的 `builtins-<三元组>` 目标，不加的话配置阶段报 `could not find TARGET builtins-<三元组>` 。compiler-rt 认得这几个 GPU 架构，会多编出对应的 builtins(bitcode)。
  > `amdgcn-amd-amdhsa-llvm` 的 builtins 要加 `BUILTINS_amdgcn-amd-amdhsa-llvm_CMAKE_C_FLAGS="-nogpulib"` : 这个三元组上 clang 会自动去链接 libclc，
  > 而 libclc 要等它的 builtins 编完才开始编，不加的话 builtins 构建里的编译器检查全都失败
+ [installer-bootstrap.sh][14]: SPIR-V 目标的 libclc 另存一份链接好的 bitcode 为 `libclc.bc`
  > 上游给 SPIR-V 目标装的是 `libclc.spv` 和 `libclc.a` (各个源文件的 bitcode)，clang 的 `spirv64` 目标用 `-mlink-builtin-bitcode` 链接的是链接好的 bitcode，
  > 它只是 libclc 构建过程的中间产物，脚本从构建目录里拷一份到 clang 找 libclc 的地方
  >
  > 没有启用的运行库(都实际试过): `llvm-libgcc`、`offload`、`libsycl`、`orc-rt` ，原因见上面的“默认编译目标”
+ [installer-bootstrap.sh][14]: 安装后生成 `$PREFIX_DIR/bin/<目标三元组>.cfg` ，内容是 `-Wl,-rpath,$PREFIX_DIR/lib/<目标三元组>`
  > libomp 是动态库(上游默认)，工具链又不在系统的库目录里，不加 rpath 的话 `-fopenmp` 编译出的程序运行时会报
  > `libomp.so: cannot open shared object file` 。clang、clang++ 都会自动读取可执行文件旁边的 `<三元组>.cfg` ，
  > 它只对链接起作用，编译时不会产生 “argument unused” 告警(实测过 `-c` 、 `-fsyntax-only` 、 `-E` 、 `-static` 、 `-shared` 都没有问题)。
  >
  > 没有把 libomp 编成静态库: 静态的 `libomp.a` 会引用 compiler-rt 的 `__divxc3` ，后者依赖 libm 的 `fmaxl` 、 `logbl` ，
  > 而 C 程序的链接命令里没有 `-lm` ， `clang -fopenmp x.c` 会直接链接失败(C++ 不受影响)
+ [installer-bootstrap.sh][14]: 传给 LLVM 的目标三元组改成 clang 规范化后的形式(gcc 报的 `x86_64-linux-gnu` → `x86_64-unknown-linux-gnu` )
  > clang 查找运行库、找 `<三元组>.cfg` 用的都是规范化后的三元组，按 `LLVM_DEFAULT_TARGET_TRIPLE` 的原样生成的目录名和文件名它都对不上
  > (之前暴露出来的是 flang-rt 的库装在 `x86_64-linux-gnu/` 目录里找不到；20.1 没启用 flang，所以更早没发现)。
  > 规范化之后 clang 照样能找到系统的 gcc (它会按多个三元组去找)， `-stdlib=libstdc++` 不受影响
+ All: `LLVM_ENABLE_LTO` 由全量 LTO 改为 `Thin` (ThinLTO)，上游自己的发布版(带 mlir)用的也是 ThinLTO
  > 全量 LTO 链接 mlir 的工具时基本是单线程的，又慢又占内存(本机测试光链接 clang 一个就要 15 分钟以上)。
  > ThinLTO 会用上所有的核，但 lld 在每次链接里默认按核数开线程，多个链接同时跑会把内存吃光，
  > 所以 [installer-bootstrap.sh][14] 里按 `并行编译作业数 / 并行链接数` 给第二阶段的链接加了 `-Wl,--thinlto-jobs` (同时显式写上 `-fuse-ld=lld` ，因为配置阶段的编译器检查用的是默认链接器，不一定认识这个 lld 专属的选项)。
  > 想改回全量 LTO: 把 [`distribution-stage1.cmake`][11] 的 `BOOTSTRAP_LLVM_ENABLE_LTO` 和 [`distribution-stage2.cmake`][12] 的 `LLVM_ENABLE_LTO` 改成 `ON` (20.1 就是 `ON` )
+ [installer-bootstrap.sh][14]: 编译并发数按 CPU 和可用内存自动计算(见上面的“编译脚本使用示例”)，通过 `LLVM_PARALLEL_COMPILE_JOBS` 和 `LLVM_PARALLEL_LINK_JOBS` 传给两个阶段
+ [installer-bootstrap.sh][14]: 编译器来自 GCC Installer 编出来的工具链时( `CC` 所在的目录里有 `load-gcc-envs.sh` )，装进 `$PREFIX_DIR` 的东西不去依赖那个工具链的 `lib` 目录:
  > 那个工具链的 gcc 默认会搜它自己的 `include` 和 `lib` : `<iconv.h>` 是 libiconv 的，libxml2 会链接工具链的 `libiconv` ；lldb 链接工具链的 `libpython.so` 。
  > 它们都不在 `$PREFIX_DIR` 下。办法是: libxml2 的 cmake 把工具链加进查找路径，并且静态链接工具链的 `lib/libiconv.a` (装出来的 libxml2.so 不再依赖 `libiconv.so` )；
  > 用的 python 是工具链的那份时，在 `$PREFIX_DIR/lib` 里放一个指向它的 `libpython.so.<版本>` 的相对链接，lldb 靠自己的 rpath( `$ORIGIN/../lib` )就能找到。
  > lldb 和 libedit 链接、运行都用工具链里的 ncurses: 第二阶段通过 `BOOTSTRAP_CURSES_INCLUDE_DIRS` 、 `BOOTSTRAP_CURSES_LIBRARIES` 、
  > `BOOTSTRAP_PANEL_LIBRARIES` 把 lldb 的 curses 库指定成工具链里的(头文件还是系统里的，和工具链自己的程序一样)，libedit 的 configure 加上 `-L<工具链>/lib` ；
  > `$PREFIX_DIR/lib` 里放 `libncurses.so.6` 等四个按 soname 命名的相对链接，运行时 lldb 和 libedit 靠自己的 rpath 加载到的就是工具链里的那套
  > (见 NOTICE 里的 **lldb 和编译器工具链的 python** )。
  > 工具链的 `lib` 目录本身不加进 rpath: 那里还有 ncurses、zlib 这些系统里也有的库，程序运行时加载到的会变成工具链里的版本而不是链接时用的那份
  > (GCC Installer 的 ncurses 没有符号版本，lldb 每次启动都会报 `no version information available`)。只有第一阶段和 swig 把它加进 rpath:
  > 第一阶段只在构建过程中运行；swig 会安装进 `$PREFIX_DIR/bin` ，它链接的就是工具链的 libstdc++，运行时也要从那里加载。
  > 用 `CC=/usr/bin/gcc` 这类系统自带的编译器时不受影响
+ [installer-bootstrap.sh][14]: Python 用编译器所在工具链自带的(见上面的 **Python** )，它的 `Python3_EXECUTABLE` 直接传给 cmake，不靠 PATH 去找
+ [installer-bootstrap.sh][14]: `load-llvm-envs.sh` 生成的规则: 编译器工具链的 `lib` 目录只在装出来的程序确实需要时(用 `ldd` 在干净环境里检查出有找不到的库，
  或者用了 `-g` 指定 gcc 工具链)才加进 `LD_LIBRARY_PATH` ；python 不是 `$PREFIX_DIR` 里那份时，把装着 lldb 模块的目录加进 `PYTHONPATH`
+ [installer-bootstrap.sh][14]: LLVM 装好之后用装好的 clang 再构建一份 LLVM libc，步骤照上游的 [full_host_build.md](https://github.com/llvm/llvm-project/blob/main/libc/docs/full_host_build.md) :
  `cmake -S runtimes -DLLVM_ENABLE_RUNTIMES="libc;compiler-rt" -DLLVM_LIBC_FULL_BUILD=ON -DLLVM_LIBC_INCLUDE_SCUDO=ON ...` ，装进 `$PREFIX_DIR/llvm-libc-sysroot/usr` 。
  > `libc.a` 、 `libm.a` 、 `libmvec.a` 、 `crt1.o` 等在 `usr/lib/` 下。Linux 内核头文件从 `/usr/include` 复制( `linux` 、 `asm-generic` 、 `asm` )，clang 的资源头文件从工具链里复制。
  >
  > 独立构建的 compiler-rt 装在 `usr/lib/linux/` 下(文件名带架构后缀)，而 clang 到 `usr/lib/clang/23/lib/<三元组>/` 里找不带后缀的 `libclang_rt.builtins.a` 、
  > `clang_rt.crtbegin.o` 、 `clang_rt.crtend.o` (和第二阶段装进工具链的布局一样)，脚本补了这三个链接。
  >
  > 最后生成 `bin/llvm-libc-clang` (clang 的符号链接)和 `bin/llvm-libc-clang.cfg` ( `--target=<三元组去掉环境部分>-llvm` 、 `--sysroot` 、 `-resource-dir` 、
  > `--rtlib=compiler-rt` 、 `--unwindlib=none` 、 `-static` )，并用它编一个 hello world 验证能跑。目标三元组用 `-llvm` 环境(和上游文档一致)，上面 compiler-rt 的链接也是按它建的。
  > 不要再给 `llvm-libc-clang` 传 `--target` : clang 是按“可执行文件名(去掉 `clang` )-clang.cfg”找到这个配置文件的，
  > 命令行上写了 `--target` 它就改成按那个三元组去找，`llvm-libc-clang.cfg` 就不生效了。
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
  >     mlir_apfloat_wrappers)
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
  + `-fopenmp` 编译出的程序不用设 `LD_LIBRARY_PATH` 就能运行: 安装脚本生成 `$PREFIX_DIR/bin/<目标三元组>.cfg` ，给链接出来的程序加上运行库目录的 rpath (见“编译选项”一节)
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
+ 2026-11-28
  + 面向 C/C++: 去掉 Fortran 前端 `flang` 和它的运行库 `flang-rt` (连同 Fortran 模块文件)，组件列表和工具列表里都不再有它们
  + 启用 libclc: 第二阶段加上 AMDGPU、NVPTX、SPIR-V 三个后端，按设备三元组(AMD 两种写法、NVIDIA、SPIR-V)各编一份 libclc；
    运行库目标要同时加进 `LLVM_BUILTIN_TARGETS` (见“编译选项”一节)。SPIR-V 目标另存一份链接好的 bitcode 作为 `libclc.bc`
  + 启用 LLVM libc: LLVM 装好之后用装好的 clang 构建完整模式的 libc，装进独立的 sysroot `$PREFIX_DIR/llvm-libc-sysroot/` ，
    用 `bin/llvm-libc-clang` 编 C 程序 (见 NOTICE 里的 **LLVM libc** 和“编译选项”一节)
  + Python 改为用编译器所在工具链自带的(GCC Installer 编出来的)，模块齐(含 `yaml` )时直接用，没有的时候才在 `$PREFIX_DIR` 里编一份；
    编译 LLVM libc 要用 PyYAML 的 `yaml` 模块，缺的时候按纯 Python 包装进用的那个 python
  + 编译并发数改为按 CPU 和可用内存自动计算，可用 `-j` 选项或 `LLVM_PARALLEL_*` 环境变量调整 (见“编译脚本使用示例”)
  + 修复用 GCC Installer 编出来的工具链当编译器时的问题(README 的示例就是这么用的): libxml2 的 cmake 去工具链里找 libiconv 并静态链接；
    之前只在 `PATH` 里正好有那个工具链时才能编过
  + 装出来的东西不依赖编译器工具链的 `lib` 目录(那个目录里还有 ncurses 等系统里也有的库，加进 rpath 会让 lldb 启动时报
    `no version information available` ): lldb 用的 `libpython.so` 改为在 `$PREFIX_DIR/lib` 里放一个链接，工具链的 `lib` 目录只进不安装的第一阶段和 swig 的 rpath；
    `load-llvm-envs.sh` 只在需要时才把它加进 `LD_LIBRARY_PATH` ，并把 lldb 的 Python 模块目录加进 `PYTHONPATH` ，`source` 之后可以直接 `import lldb`
  + 修复在编译器工具链那份 python 的进程里 `import lldb` 失败( `undefined symbol: _nc_safe_fopen` ，系统的 ncurses 和工具链的是两个版本):
    lldb 和 libedit 链接、运行都用工具链里的 ncurses，`$PREFIX_DIR/lib` 里放按 soname 命名的相对链接
  + openmp 不再编 libarcher 和 libompd: 它们要动态链接 libc++，而这个工具链的 libc++ 只有静态库，编出来的 `libarcher.so` 和 `libompd.so` 加载不了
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
[16]: https://github.com/yaml/pyyaml
