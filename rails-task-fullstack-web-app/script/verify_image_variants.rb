# Docker イメージの中で、許可している全画像形式のサムネイルを生成できるかを確かめる（#201）。
#
# ImageMagick は実行時に呼び出す外部コマンドのため、イメージに入っていなくてもビルドは成功し、
# サムネイルを表示した瞬間に初めて失敗する（#183）。パッケージの有無だけを見ても、
# 形式ごとの対応（WebP 等）までは分からないため、実際に変換する。
#
# 実行: make docker-check（CI の Docker image ジョブも同じ target を使う）
# DB には接続しない。blob の保存を通さず、画面と同じ Active Storage の変換処理だけを呼ぶ。

require "tempfile"

SOURCE_SIZE = [ 400, 300 ].freeze
# tasks/show・tasks/_form のサムネイルと同じ指定。
LIMIT = [ 120, 120 ].freeze
# 縦横比 4:3 を保ったまま LIMIT に収めた大きさ。
EXPECTED_SIZE = [ 120, 90 ].freeze

Task::IMAGE_CONTENT_TYPES.each do |content_type|
  format = content_type.delete_prefix("image/")

  Tempfile.create([ "source", ".#{format}" ], binmode: true) do |source|
    MiniMagick.convert do |convert|
      convert.size SOURCE_SIZE.join("x")
      convert << "xc:red"
      convert << "#{format}:#{source.path}"
    end

    variation = ActiveStorage::Variation.wrap(resize_to_limit: LIMIT, format: format)
    variation.transform(source) do |output|
      image = MiniMagick::Image.new(output.path)
      actual = [ image.type.downcase, image.dimensions ]
      abort "NG: #{content_type} の変換結果が想定と違います: #{actual.inspect}" if actual != [ format, EXPECTED_SIZE ]
    end
  end

  puts "OK: #{content_type} -> #{EXPECTED_SIZE.join("x")}"
end
