#!/bin/bash

# MiniCalendar 快速启动脚本

echo "🚀 启动 MiniCalendar..."

# 查找构建的应用
APP_PATH=$(find ~/Library/Developer/Xcode/DerivedData/MiniCalendar-*/Build/Products/Debug/MiniCalendar.app 2>/dev/null | head -n 1)

if [ -z "$APP_PATH" ]; then
    echo "❌ 未找到构建的应用，请先构建项目："
    echo "   xcodebuild -project MiniCalendar.xcodeproj -scheme MiniCalendar -configuration Debug build"
    exit 1
fi

echo "📂 应用路径: $APP_PATH"

# 关闭已运行的实例
killall MiniCalendar 2>/dev/null

# 启动应用
open "$APP_PATH"

echo "✅ MiniCalendar 已启动！"
echo "💡 请在状态栏查看日历图标"
echo ""
echo "📝 使用说明："
echo "   - 点击状态栏日历图标打开面板"
echo "   - 点击左右箭头切换月份"
echo "   - 点击面板外区域关闭"
