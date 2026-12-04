# A02.5 极短视口弹窗错误可见性

325实际图审发现：740×320、2倍文字、键盘占120逻辑像素时，数值弹窗标题和动作消耗几乎全部剩余高度，错误Text存在但看不见。已收错误hitTestable为0的真实反例。

AppDialog新增默认关闭的allowShortViewportScroll，由共享SettingsDialogFrame启用。按真实可用约束、当前标题测量、文字缩放和动作触控预算决定是否将整框内容滚动；普通高度仍固定标题/动作，scrollable:false自滚列表不进入该路径。不缩字号、不复制标题或按钮风格，忙态、Enter/Esc及宽度/边距保持。

标题、正文和动作的稳定子树跨布局重挂，输入State/controller/焦点保留；错误出现后可阅读、纠正合法值并保存。分支只改变布局，不改变取值范围和输入验证。

## 同尺寸实际组件图

- [横屏错误改前](verify/landscape-error-before.png)、[改后](verify/landscape-error-after.png)：同740×320/2x/键盘120。
- [手机大字错误](verify/phone-error-after.png)。

图为真实Flutter组件生成数据；黑色留白代表模拟键盘占用，未画假键盘，不是物理手机截图。
