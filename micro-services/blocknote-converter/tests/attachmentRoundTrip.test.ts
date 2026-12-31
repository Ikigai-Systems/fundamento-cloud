import {convertBlocksToMarkdown, convertMarkdownToBlocks} from "../src/converters";

const fileBlock = {
  id: "b1",
  type: "file",
  props: {name: "report.csv", url: "attachment:4209", caption: ""},
  children: [],
};

describe("attachment round-trip", () => {
  it("emits the embed form for a file block", async () => {
    // The link form `[name](url)` cannot be parsed back into a file block: BlockNote drops
    // custom URL schemes when parsing an anchor, so it would silently lose the attachment.
    const markdown = await convertBlocksToMarkdown([fileBlock] as any);

    expect(markdown).toContain("![report.csv](attachment:4209)");
    // and never the bare link form, which is the one that cannot be parsed back
    expect(markdown).not.toMatch(/(?<!!)\[report\.csv\]\(attachment:4209\)/);
  });

  it("survives blocks → markdown → blocks without losing the url", async () => {
    const markdown = await convertBlocksToMarkdown([fileBlock] as any);
    const blocks = await convertMarkdownToBlocks(markdown);

    const file = blocks.find((b: any) => b.type === "file");
    expect(file).toBeDefined();
    expect(file.props.url).toBe("attachment:4209");
    expect(file.props.name).toBe("report.csv");
  });

  it("leaves ordinary inline links alone", async () => {
    const paragraph = {
      id: "b2",
      type: "paragraph",
      props: {},
      content: [
        {
          type: "link",
          href: "https://example.com",
          content: [{type: "text", text: "a real link", styles: {}}],
        },
      ],
      children: [],
    };

    const markdown = await convertBlocksToMarkdown([paragraph] as any);
    expect(markdown).toContain("[a real link](https://example.com)");
    expect(markdown).not.toContain("![a real link]");

    const blocks = await convertMarkdownToBlocks(markdown);
    const link = blocks[0].content.find((c: any) => c.type === "link");
    expect(link.href).toBe("https://example.com");
  });

  it("survives a video block round-trip", async () => {
    const video = {
      id: "b4",
      type: "video",
      props: {name: "clip.mp4", url: "attachment:777.mp4", caption: ""},
      children: [],
    };

    const blocks = await convertMarkdownToBlocks(await convertBlocksToMarkdown([video] as any));

    expect(blocks[0].type).toBe("video");
    expect(blocks[0].props.url).toBe("attachment:777.mp4");
  });

  it("survives an inline link using the internal attachment: scheme", async () => {
    // Blocks address attachments as attachment:<id> so a document can be served through
    // the authenticated or the public route without naming either. BlockNote drops hrefs
    // outside its scheme allowlist, so the editor is configured to permit this one.
    const paragraph = {
      id: "b5",
      type: "paragraph",
      props: {},
      content: [
        {type: "text", text: "see ", styles: {}},
        {
          type: "link",
          href: "attachment:1234",
          content: [{type: "text", text: "Pierwsza wersja", styles: {}}],
        },
        {type: "text", text: " here", styles: {}},
      ],
      children: [],
    };

    const markdown = await convertBlocksToMarkdown([paragraph] as any);
    expect(markdown).toContain("[Pierwsza wersja](attachment:1234)");
    // and never the embed form, which would render a second copy of the file
    expect(markdown).not.toContain("![Pierwsza wersja]");

    const blocks = await convertMarkdownToBlocks(markdown);
    const link = blocks[0].content.find((c: any) => c.type === "link");
    expect(link.href).toBe("attachment:1234");
    expect(link.content[0].text).toBe("Pierwsza wersja");
  });

  it("still drops a javascript: href", async () => {
    // Widening the allowlist must not widen it to anything dangerous.
    const blocks = await convertMarkdownToBlocks("[click](javascript:alert(1))");

    expect(blocks[0].content.find((c: any) => c.type === "link")).toBeUndefined();
  });

  describe("a script URL cannot get in", () => {
    // Every href and url the editor would follow, as a browser would read it: it ignores tabs,
    // newlines and other control characters at the front of a URL and inside its scheme.
    const followed = (node: any, out: string[] = []): string[] => {
      if (Array.isArray(node)) node.forEach((item) => followed(item, out));
      else if (node && typeof node === "object") {
        if (node.type === "link" && typeof node.href === "string") out.push(node.href);
        if (["file", "video", "audio"].includes(node.type) && node.props?.url) out.push(node.props.url);
        Object.values(node).forEach((value) => followed(value, out));
      }
      return out;
    };
    // Not percent-decoded first: a browser reads the scheme before it decodes anything, so
    // `%09javascript:` is a relative path, which is what the Markdown parser turns a leading tab into.
    // eslint-disable-next-line no-control-regex
    const asBrowserReads = (url: string) => url.replace(/[\u0000-\u0020\u00A0\u1680\u180E\u2000-\u2029\u205F\u3000]/g, "").toLowerCase();
    const dangerous = /^(javascript|vbscript|data):/;

    const sources: Array<[string, string]> = [
      ["a Markdown link", "[click](javascript:alert(1))"],
      ["a Markdown link behind a tab", "[click](<&#9;javascript:alert(1)>)"],
      ["a Markdown link behind a control character", "[click](<&#1;javascript:alert(1)>)"],
      ["an HTML anchor", '<a href="javascript:alert(1)">click</a>'],
      ["an HTML anchor behind a tab", '<a href="&#9;javascript:alert(1)">click</a>'],
      ["an HTML anchor with a newline in the scheme", '<a href="java&#10;script:alert(1)">click</a>'],
      ["a Markdown file embed", "![name](javascript:alert(1))"],
      ["a Markdown file embed behind a tab", "![name](<&#9;javascript:alert(1)>)"],
      ["a Markdown video embed", "![name](javascript:alert(1).mp4)"],
      ["a Markdown audio embed", "![name](vbscript:x.mp3)"],
      ["an HTML file block", '<div data-content-type="file" data-url="javascript:alert(1)" data-name="x"></div>'],
      ["an HTML file block behind a tab", '<div data-content-type="file" data-url="&#9;javascript:alert(1)" data-name="x"></div>'],
      ["an HTML video block", '<div data-content-type="video" data-url="javascript:alert(1)"></div>'],
      ["an HTML audio block", '<div data-content-type="audio" data-url="data:text/html,x"></div>'],
    ];

    it.each(sources)("leaves no script URL from %s", async (_label, markdown) => {
      const blocks = await convertMarkdownToBlocks(markdown);

      expect(followed(blocks).filter((url) => dangerous.test(asBrowserReads(url)))).toEqual([]);
    });

    it("keeps the link text and the file name when it drops the URL", async () => {
      const link = await convertMarkdownToBlocks('before <a href="javascript:alert(1)">click here</a> after');
      expect(JSON.stringify(link)).toContain("click here");

      const file = await convertMarkdownToBlocks('<div data-content-type="file" data-url="javascript:alert(1)" data-name="report.csv"></div>');
      expect(file.find((b: any) => b.type === "file")?.props.name).toBe("report.csv");
    });

    it("leaves the links and file URLs that are fine", async () => {
      for (const [url, type] of [
        ["https://example.com/report.pdf", "file"],
        ["/files/report.pdf", "file"],
        ["attachment:abc123.pdf", "file"],
        ["onboardingContent:folder/clip.pdf", "file"],
        ["https://example.com/clip.mp4", "video"],
        ["https://example.com/clip.mp3", "audio"],
      ]) {
        const blocks = await convertMarkdownToBlocks(`![name](${url})`);

        expect(blocks.find((b: any) => b.type === type)?.props.url, url).toBe(url);
      }

      const links = await convertMarkdownToBlocks("[a](https://example.com) [b](mailto:a@example.com) [c](attachment:abc123.png) [d](/relative) [e](#anchor)");
      expect(followed(links)).toEqual(["https://example.com", "mailto:a@example.com", "attachment:abc123.png", "/relative", "#anchor"]);
    });
  });

  it("keeps image blocks on the embed form they already used", async () => {
    const image = {
      id: "b3",
      type: "image",
      props: {name: "pic.png", url: "attachment:4045.png", caption: ""},
      children: [],
    };

    const markdown = await convertBlocksToMarkdown([image] as any);
    const blocks = await convertMarkdownToBlocks(markdown);

    expect(blocks[0].type).toBe("image");
    expect(blocks[0].props.url).toBe("attachment:4045.png");
  });

  describe("captions, names and ids of media blocks", () => {
    const media = (type: string, url: string, name: string, caption: string) => ({
      id: `${type}-1`,
      type,
      props: {url, name, caption},
      children: [],
    });

    it.each([
      ["image", "attachment:42.png", "diagram.png", "System diagram"],
      ["video", "attachment:99.mp4", "demo.mp4", "A demo"],
      ["audio", "attachment:7.mp3", "memo.mp3", ""],
      ["file", "attachment:9", "report.csv", "Q3 numbers"],
    ])("round-trips a %s block with its name, caption and id", async (type, url, name, caption) => {
      const original = media(type, url, name, caption);
      const markdown = await convertBlocksToMarkdown([original] as any, {blockIds: "all"});
      const [parsed, ...rest] = await convertMarkdownToBlocks(markdown, {existingIds: "any"});

      expect(rest).toEqual([]);
      expect(parsed.id).toBe(original.id);
      expect(parsed.type).toBe(type);
      expect(parsed.props).toMatchObject({url, name, caption: type === "audio" ? "" : caption});
    });

    it("writes the caption as the title of the embed, on one line with the embed", async () => {
      const markdown = await convertBlocksToMarkdown([media("image", "attachment:42.png", "diagram.png", "System diagram")] as any);

      expect(markdown.trim()).toBe('![diagram.png](attachment:42.png "System diagram")');
    });

    it("escapes what would end the embed early", async () => {
      const original = media("file", "attachment:9", "Q3 [final].csv", 'He said "go"');
      const markdown = await convertBlocksToMarkdown([original] as any);
      const [parsed] = await convertMarkdownToBlocks(markdown);

      expect(parsed.props).toMatchObject({name: "Q3 [final].csv", caption: 'He said "go"'});
    });

    it("leaves no stray paragraph where the caption used to be", async () => {
      const markdown = await convertBlocksToMarkdown([media("video", "attachment:99.mp4", "demo.mp4", "A demo")] as any, {blockIds: "all"});

      expect(await convertMarkdownToBlocks(markdown, {existingIds: "any"})).toHaveLength(1);
    });
  });
});
