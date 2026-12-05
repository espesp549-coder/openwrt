#include <linux/module.h>
#include <linux/kernel.h>
static int __init hello_init(void) { pr_info("g5 hello: loaded\n"); return 0; }
static void __exit hello_exit(void) { pr_info("g5 hello: unloaded\n"); }
module_init(hello_init);
module_exit(hello_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("G5 phase 1 build-and-load probe");
