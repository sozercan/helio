import Foundation

func getCommentSampleData() -> CommentData {
  var commentSampleData = CommentData(id: "helioSample")
  commentSampleData.author = "Helio"
  commentSampleData.author_fullname = "t2_helio_empty_sample"
  commentSampleData.author_flair_text = "flair"
  commentSampleData.body = "My best friend was called apollo, but he passed away a few ago :("
  commentSampleData.created = Date().timeIntervalSince1970 - 115200
  commentSampleData.ups = 483
  return commentSampleData
}
