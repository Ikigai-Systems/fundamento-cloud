# Opt-in: a saved version of document two. Depends on `core`. Saving a version records its blocks
# (`document_blocks`) through the model's own hook, so there is no separate blocks case.

blocks = [
  { id: "initialBlockId", content: [{ type: "text", text: "This is a new update.", styles: {} }] },
  { id: "82bfe141-5ba1-4a74-b102-bf7fc7c64869", content: [] },
  { id: "db948229-12cb-4357-92dc-94494df434ef", content: [{ type: "text", text: "This document will be edited via public link.", styles: {} }] },
  { id: "60d83d6f-9946-4443-838b-1667abc11e4f", content: [] }
].map do |block|
  { id: block[:id], type: "paragraph", props: { textColor: "default", backgroundColor: "default", textAlignment: "left" }, content: block[:content], children: [] }
end

versions.create :published_version_1, sequential_id: 1, created_by: users.pawel, document: documents.published, content_blocks: blocks
