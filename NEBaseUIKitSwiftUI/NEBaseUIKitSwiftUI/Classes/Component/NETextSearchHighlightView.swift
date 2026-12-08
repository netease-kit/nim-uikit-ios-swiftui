// Copyright (c) 2026 NetEase, Inc. All rights reserved.

import SwiftUI

/// A one-line highlighted search result that only introduces an ellipsis when
/// the complete value does not fit the width proposed by its parent.
public struct NETextSearchHighlightView: View {
  private struct Candidate {
    let text: String
    let matchRange: NSRange
    let marks: Int
    let retained: Int
    let balance: Int
  }

  private let candidates: [Candidate]
  private let font: Font
  private let baseColor: Color
  private let highlightColor: Color

  public init(text: String,
              matchRange: NSRange?,
              font: Font,
              baseColor: Color,
              highlightColor: Color = NEUIKitSwiftUIStyle.ColorToken.searchHighlight) {
    self.candidates = Self.makeCandidates(text: text, matchRange: matchRange)
    self.font = font
    self.baseColor = baseColor
    self.highlightColor = highlightColor
  }

  public var body: some View {
    ViewThatFits(in: .horizontal) {
      ForEach(candidates.indices, id: \.self) { index in
        highlightedText(candidates[index])
          .font(font)
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)
      }
    }
  }

  private func highlightedText(_ candidate: Candidate) -> Text {
    guard candidate.matchRange.location != NSNotFound,
          NSMaxRange(candidate.matchRange) <= (candidate.text as NSString).length,
          let range = Range(candidate.matchRange, in: candidate.text) else {
      return Text(candidate.text).foregroundColor(baseColor)
    }
    return Text(String(candidate.text[..<range.lowerBound])).foregroundColor(baseColor)
      + Text(String(candidate.text[range])).foregroundColor(highlightColor)
      + Text(String(candidate.text[range.upperBound...])).foregroundColor(baseColor)
  }

  private static func makeCandidates(text: String, matchRange: NSRange?) -> [Candidate] {
    guard let matchRange,
          matchRange.location != NSNotFound,
          matchRange.location >= 0,
          NSMaxRange(matchRange) <= (text as NSString).length,
          let range = Range(matchRange, in: text),
          !range.isEmpty else {
      return makeUnmatchedCandidates(text: text)
    }

    let characters = Array(text)
    let matchStart = text.distance(from: text.startIndex, to: range.lowerBound)
    let matchEnd = matchStart + text.distance(from: range.lowerBound, to: range.upperBound)
    guard matchStart >= 0, matchEnd <= characters.count else {
      return makeUnmatchedCandidates(text: text)
    }

    var candidates = [Candidate]()
    for start in 0...matchStart {
      for end in matchEnd...characters.count {
        let content = String(characters[start..<end])
        let omittedPrefix = start > 0
        let omittedSuffix = end < characters.count
        let prefixOptions = omittedPrefix ? [true] : [false]
        let suffixOptions = omittedSuffix ? [true] : [false]

        for prefixMark in prefixOptions {
          for suffixMark in suffixOptions {
            let candidateText = (prefixMark ? "…" : "")
              + content
              + (suffixMark ? "…" : "")
            let prefixLength = prefixMark ? 1 : 0
            let beforeMatch = String(characters[start..<matchStart])
            let candidateRange = NSRange(
              location: prefixLength + beforeMatch.utf16.count,
              length: String(characters[matchStart..<matchEnd]).utf16.count
            )
            candidates.append(Candidate(
              text: candidateText,
              matchRange: candidateRange,
              marks: (prefixMark ? 1 : 0) + (suffixMark ? 1 : 0),
              retained: content.count,
              balance: -abs((matchStart - start) - (end - matchEnd))
            ))
          }
        }
      }
    }

    return candidates.sorted {
      if $0.marks != $1.marks { return $0.marks < $1.marks }
      if $0.retained != $1.retained { return $0.retained > $1.retained }
      return $0.balance > $1.balance
    }
  }

  private static func makeUnmatchedCandidates(text: String) -> [Candidate] {
    let full = Candidate(
      text: text,
      matchRange: NSRange(location: NSNotFound, length: 0),
      marks: 0,
      retained: text.count,
      balance: 0
    )
    let characters = Array(text)
    guard characters.count > 1 else {
      return [full]
    }

    // Keep the complete value as the first candidate. The layout only moves
    // to these tail-ellipsis candidates when the parent width cannot fit it.
    let truncated = (1..<characters.count).reversed().map { end in
      Candidate(
        text: String(characters[0..<end]) + "…",
        matchRange: NSRange(location: NSNotFound, length: 0),
        marks: 1,
        retained: end,
        balance: 0
      )
    }
    return [full] + truncated
  }
}
