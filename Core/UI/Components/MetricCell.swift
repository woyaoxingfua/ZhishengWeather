//
//  MetricCell.swift
//  Core / UI / Components  [App + Widget 共用]
//
//  指标格：图标 + 数值 + 单位/文字。主屏 2 列网格使用。
//

import SwiftUI

/// 单个指标单元格。
struct MetricCell: View {

    /// SF Symbol 名。
    let icon: String
    /// 主数值（含单位或文字，如「3.2 m/s 东南」）。
    let value: String
    /// 说明文案（如「风速」）。
    let caption: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(red: 0.25, green: 0.56, blue: 0.88))
                Text(caption)
                    .font(.system(size: Theme.FontSize.caption, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Text(value)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.08)
                      : Color.white.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(colorScheme == .dark
                        ? Color.white.opacity(0.12)
                        : Color.white.opacity(0.88),
                        lineWidth: 0.8)
        )
    }
}
