import Foundation

func nestComments(_ inputComments: [ListingChild<CommentData>], parentID: String) -> [Comment] {
  var rootComments: [Comment] = []
  var commentsMap: [String: Comment] = [:]

  inputComments.compactMap { x in
    if let data = x.data, let name = data.name, let commentParentID = data.parent_id, !name.hasSuffix(parentID) {
      let newComment = Comment(data: data, kind: Comment.kind(x.kind))
      commentsMap[name] = newComment
      if parentID != commentParentID {
        return newComment
      } else {
        rootComments.append(newComment)
      }
    }
    return nil
  }.forEach { x in
    if let data = x.data, let parentName = data.parent_id, let parent = commentsMap[parentName] {
      parent.childrenHelio.append(x)
    }
  }
  return rootComments
}
