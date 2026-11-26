# Linux 编译安装 GCC 16

**注意: 使用 `./installer.sh` 前请先将文件Copy到外层，确保路径上没有特殊字符和空格。**
> 某些第三方组件的构建脚本适配不是很好，特殊字符和空格会导致编译不过。

GCC 16发布啦，本脚本在之前GCC 15的基础上做了稍许更新 。

由于GCC从5开始[对版本号进行重新规范](https://gcc.gnu.org/develop.html#num_scheme)，所以这里的编译脚本以后以主版本号为准。

GCC 16的大致(C/C++)内容如下：

1. C++默认标准从 `-std=gnu++17` 切到 `-std=gnu++20` ，C++20的实现不再是实验性的(部分组件有ABI变化)。依赖旧标准的代码需要显式加 `-std=` 或做移植，详见 [porting notes](https://gcc.gnu.org/gcc-16/porting_to.html)
2. 实现大量C++26功能: 反射(Reflection，需 `-std=c++26 -freflection` )、契约(Contracts)、扩展语句、 `constexpr` 异常、 `define_static_string/object/array` 、结构化绑定引入pack等
3. 补全部分C++23功能: P2036R3(lambda尾置返回类型的作用域)、P2590R2(显式生命周期管理)、P2246R1(诊断文本的字符编码)
4. C语言继续补全C2y功能: 表达式中可以使用静态断言；对以前属于未定义行为、现在是约束冲突的场景增加了诊断
5. C++诊断信息(尤其是模板相关)改为层级结构展示，可通过 `-fno-diagnostics-show-nesting` 或 `-fdiagnostics-plain-output` 恢复旧行为
6. 改进C++ Modules的实验性支持，新增 `--compile-std-module` 选项
7. libstdc++: `std::regex` 改用堆上的栈，匹配较长字符串时不再栈溢出；严格模式下 `std::is_integral<__int128>` 等trait也为true

详见: https://gcc.gnu.org/gcc-16/changes.html

## 编译安装 GCC 16.X.X

### 准备环境及依赖项

1. 支持 ISO C++ 14 的编译器（GCC 5.4及以上，版本过低时脚本会先编译 GCC 12.4.0 作为中间版本）
2. C标准库及头文件
3. 用于创建Ada编译器的GNAT
4. 支持POSIX的shell或GNU bash
5. POSIX或SVR4的 awk工具
6. GNU binutils
7. gzip 版本1.2.4及以上     （可由GNU镜像列表 http://www.gnu.org/prep/ftp.html 或自动选择最佳镜像 http://ftpmirror.gnu.org 下载 ）
8. bzip2 版本 1.0.2及以上    （此处可下载 http://www.bzip.org/）
9. GNU make 工具 版本3.80及以上 （可由GNU镜像列表 http://www.gnu.org/prep/ftp.html 或自动选择最佳镜像 http://ftpmirror.gnu.org 下载 ）
10. GNU tar工具 版本1.14及以上   （可由GNU镜像列表 http://www.gnu.org/prep/ftp.html 或自动选择最佳镜像 http://ftpmirror.gnu.org 下载 ）
11. perl 版本5.6.1-5.6.24      （此处可下载 http://www.perl.org/）
12. tar或zip和unzip工具 （此处可下载 http://www.info-zip.org）
13. gmp库 版本4.3.2及以上 （可由GNU镜像列表 http://www.gnu.org/prep/ftp.html 或自动选择最佳镜像 http://ftpmirror.gnu.org 下载 ）
14. mpfr库 版本3.1.0及以上 （可由GNU镜像列表 http://www.gnu.org/prep/ftp.html 或自动选择最佳镜像 http://ftpmirror.gnu.org 下载 ）
15. mpc库 版本1.0.1及以上 （可由GNU镜像列表 http://www.gnu.org/prep/ftp.html 或自动选择最佳镜像 http://ftpmirror.gnu.org 下载 ）
16. isl 版本 0.15及以上 （可由GNU镜像列表 http://www.gnu.org/prep/ftp.html 或自动选择最佳镜像 http://ftpmirror.gnu.org 中gcc目录中的infrastructure目录下载 ）
17. zstd
18. awk
19. m4
20. automake
21. autoconf
22. gettext
23. gperf
24. cmake
25. rsync *[非必须，用于把系统的CA证书导入内部编译的openssl。缺失时导入步骤会静默跳过，内部openssl里不会有可用的CA证书]*

## 我编译的环境

### 系统

WSL2(Debian 13)

### 编译的依赖库和工具

+ m4 latest
+ autoconf latest
+ automake 1.20
+ libtool 2.6.2
+ pkgconfig 0.29.2
+ gmp 6.3.0
+ mpfr 4.2.2
+ mpc 1.4.1
+ isl 0.27
+ libatomic_ops 7.10.0
+ bdw-gc 8.2.12
+ zstd 1.6.0
+ openssl 3.5.9
+ libexpat 2.11.0
+ libxcrypt 4.5.2
+ gdbm latest
+ readline 8.3

### 编译目标

+ gcc 16.2.0
+ bison 3.8.2
+ binutils 2.47
+ python 3.15.2 *[按需]*
+ gdb 18.1
+ global 6.7
+ lz4 1.11.1 *[非必须]*
+ zlib 1.4 *[非必须]*
+ libffi 3.8.2 *[非必须]*
+ ncurses 6.6 *[非必须]*
+ xz 5.8.4 *[非必须]*
+ libiconv 1.19.1 *[非必须]*
+ mold 2.42.1

### 注

+ (所有的库都会被安装在**$PREFEX_DIR**里)

### 额外建议

给特定用户安装 gdb的pretty-printer 用以友好打印stdc++的stl容器

1. 在执行 install.sh 脚本前安装 ncurses-devel 和 python-devel， 用于编译gdb和开启python功能
2. gdb载入后可使用 ```so [安装目录]/load-libstdc++-gdb-printers.py``` 手动加载gdb的pretty printers

### 兼容性说明

+ GCC 16自身的头文件依赖C23特性，脚本编译GCC时会移除其他组件(如m4、pkg-config)加到 `CFLAGS` 里的 `-std=xxx`
+ binutils 2.47的源码包不再包含gold，安装的binutils中不会有 `ld.gold` ，脚本保留 `--enable-gold` 以兼容旧版本(没有gold时该选项会被忽略)
+ openssl使用3.5 LTS。openssl 4.x移除了python 3.15仍在使用的 `OPENSSL_sk_set_thunks` ，会导致python的 `_ssl` 模块不可用
+ mold使用2.42.1。mold 3.x改为Rust实现，不再支持cmake构建
+ gdb链接和运行时都使用工具链自带的终端库。gdb和readline按 `termcap、tinfow、tinfo...` 的顺序探测 `tgetent` ，而ncurses不提供libtermcap，所以脚本在安装ncurses后补一个 `libtermcap.so -> libtinfo.so` 的别名。否则gdb会链接到系统的libtermcap/libtinfo，运行时又因为RPATH加载工具链里的libtinfo，每次启动都打印 `no version information available`

### History

+ 2026-11-27
  + 修复gdb的终端库: 安装ncurses后补 `libtermcap.so -> libtinfo.so` 和 `libtermcap.a -> libtinfo.a` 的别名，gdb链接和运行时都用工具链自带的库，
    不再每次启动都打印 `no version information available` (见“兼容性说明”)
+ 2026-11-26    Created
  + gcc -> 16.2.0
  + binutils -> 2.47
  + automake -> 1.20
  + libtool -> 2.6.2
  + mpc -> 1.4.1
  + isl -> 0.27
  + libatomic_ops -> 7.10.0
  + bdw-gc -> 8.2.12
  + zlib -> 1.4
  + libffi -> 3.8.2
  + ncurses -> 6.6
  + libexpat -> 2.11.0
  + libxcrypt -> 4.5.2
  + readline -> 8.3
  + python -> 3.15.2
  + gdb -> 18.1
  + global -> 6.7
  + libiconv -> 1.19.1
  + xz -> 5.8.4
  + zstd -> 1.6.0
  + lz4 -> 1.11.1
  + openssl -> 3.5.9
  + mold -> 2.42.1
