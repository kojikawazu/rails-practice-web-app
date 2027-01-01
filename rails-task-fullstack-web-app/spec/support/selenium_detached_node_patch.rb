# 画面遷移中に Chrome が返すエラーを、Capybara がやり直せる種類に読み替えるパッチ（#203）。
#
# 要素を調べている途中でページが切り替わると、ChromeDriver は通常 StaleElementReferenceError を返し、
# Capybara は待機時間内で要素を探し直す。ところが切り替わりの瞬間に当たると、同じ状況なのに
# UnknownError（"Node with given id does not belong to the document"）を返すことがある。Capybara は
# UnknownError をやり直さないため、spec が実行ごとに違う場所で落ちる。
#
# - UnknownError 全体をやり直しの対象にしない。分類できないエラー全般に使われる種類で、本物の異常まで
#   待機時間いっぱい隠してしまう。文言が一致するものだけを読み替える。
# - Capybara の個々の操作ではなく Selenium の Bridge で読み替える。表示判定・テキスト取得・クリックなど、
#   要素を扱うどのコマンドでも起きるため。元の例外は cause に残る。
#
# 削除条件: ChromeDriver がこの状況で StaleElementReferenceError を返すか、Capybara がこの文言を
# やり直すようになったら、spec/system/detached_node_error_js_spec.rb とともに削除する。
module SeleniumDetachedNodePatch
  DETACHED_NODE_MESSAGE = "Node with given id does not belong to the document".freeze

  private

  # @raise [Selenium::WebDriver::Error::StaleElementReferenceError] 調べていた要素がページから無くなった場合
  def execute(...)
    super
  rescue Selenium::WebDriver::Error::UnknownError => e
    raise unless e.message.include?(DETACHED_NODE_MESSAGE)

    raise Selenium::WebDriver::Error::StaleElementReferenceError, e.message
  end
end

Selenium::WebDriver::Remote::Bridge.prepend(SeleniumDetachedNodePatch)
