# Opt-in: gives the shared documents Yjs content. `seed "cases/document_content"` in a spec.
yjs = File.binread(Rails.root.join("app/templates/space.yjs"))
[documents.draft, documents.published].each { |document| document.content_or_build.update!(sync: yjs) }
