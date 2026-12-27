# vocal-score-annotator
项目定位与核心特性：
“先读谱、后分析、再标注”的 5 阶段工作流，支持 2x 高清放大核对与 -StripThirdPartyTextLayer 清理残留 OCR/误译文本层；
五色可视化标注规范（红换气、蓝难点、绿情感、紫咬字、黑 [ ] 建议力度与 [钢] 伴奏协同）及符号定义；
中、意双语声乐语言学支持（中文声韵/声调协调/双高潮解析；意大利语 IPA/五元音统一/双辅音不断气/sinalefe/copertura）；
Windows 原生全自动零遮挡校验（先扫描四分区空白走廊 B1–B4，再执行原谱像素碰撞与文本重叠双校验，仅在 Score collisions: 0 | T2T overlaps: 0 时才通过无头 Microsoft Edge 编译高清矢量叠印 PDF）。
输出成果说明：对应生成 <曲名>_演唱分析报告与标注清单.md 与 <曲名>_考试标注版.pdf。
目录结构、运行环境要求（Windows PowerShell 5.1+ / Edge）、全局与项目级安装方式、使用示例。
