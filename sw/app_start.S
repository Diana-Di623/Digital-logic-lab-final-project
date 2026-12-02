/* app_start.S —— 可加载应用的入口（由 shell 通过函数指针调用）
 *
 * 关键区别 vs start.S：
 *   - **不设 sp**（复用 shell 的栈，返回后 shell 继续用同一个栈）
 *   - `ret` 返回调用者（shell 的 `jalr`），而不是死循环
 *
 * 所以 shell 里可以这样调用：
 *   int (*fn)(int, char **) = (int (*)(int, char **))entry;
 *   fn(argc, argv);
 *   // 返回后 shell 继续
 */
    .section .text.start, "ax"
    .globl _start
/* 尾调用：不能 call main 之后再 ret（ra 被 jal 覆盖会死循环），用 j main */
_start:
    j       main

    .size _start, .-_start
