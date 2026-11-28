# 高速周边效果

`assets/speed_periphery.gdshader` 参考并改编以下公开 CC0 代码：

- Yusuf1233, Radial Blur, https://godotshaders.com/shader/radial-blur-3/
- axilirate, Speed Lines Shader for Godot 4, https://godotshaders.com/shader/speed-lines-shader-for-godot-4/
- CC0 1.0: https://creativecommons.org/publicdomain/zero/1.0/

修改包括六次总采样、车身中心清晰遮罩、速度驱动强度、无需噪声纹理的稀疏极坐标疾风线和独立 HUD 分层。Compatible/GLES3 不需要计算着色器或运动矢量。

这是模拟速度感的周边径向模糊，不是基于逐物体速度矢量的运动模糊。110 km/h 开始渐入，200 km/h 达到最高强度。暂停、菜单和过场自动关闭。

Godot screen-reading 机制说明：https://docs.godotengine.org/en/stable/tutorials/shaders/screen-reading_shaders.html
