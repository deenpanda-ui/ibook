import Foundation

/// Небольшая оригинальная история в формате FB2 — чтобы попробовать приложение без своих файлов.
enum SampleBook {
    static let fileName = "the-clockmakers-apprentice.fb2"

    static var data: Data { Data(fb2.utf8) }

    static let fb2 = """
    <?xml version="1.0" encoding="UTF-8"?>
    <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
      <description>
        <title-info>
          <genre>prose</genre>
          <author><first-name>Lingua</first-name><last-name>Reader</last-name></author>
          <book-title>The Clockmaker's Apprentice</book-title>
          <lang>en</lang>
        </title-info>
      </description>
      <body>
        <section>
          <title><p>Chapter One</p><p>The Shop on Willow Street</p></title>
          <epigraph>
            <p>Time is the only thing we cannot borrow.</p>
            <text-author>An old proverb</text-author>
          </epigraph>
          <p>At the end of Willow Street, between a bakery and a bookshop, there was a narrow door with a brass bell above it. Most people walked past without noticing it. Those who did notice it usually stopped, because the window behind the door was full of clocks.</p>
          <p>There were tall clocks and tiny clocks, clocks shaped like owls and clocks shaped like ships. Every one of them was ticking, and yet, strangely, they all showed different times.</p>
          <p>Emma was eleven years old when she first pushed that door open. She had come in from the rain, holding a broken pocket watch that had belonged to her grandfather. Her hands were cold, and her heart was beating faster than any of the clocks.</p>
          <p>"We are closed," said a voice from the back of the shop. "But you may come in anyway."</p>
          <p>An old man stepped out from behind a curtain. He wore round glasses, a green waistcoat, and an expression of mild curiosity, as if he had been expecting someone, though not necessarily her.</p>
          <p>"My grandfather's watch stopped," Emma said quietly. "Everyone says it cannot be repaired."</p>
          <p>The old man took the watch, opened it carefully, and listened to it for a long moment. Then he smiled.</p>
          <p>"Everyone is often wrong," he said. "Come back tomorrow after school. If you want it fixed, you will have to help me fix it."</p>
        </section>
        <section>
          <title><p>Chapter Two</p><p>Lessons in Patience</p></title>
          <p>The next day, and every day after that, Emma returned to the shop on Willow Street. The old man, whose name was Mr. Abernathy, did not let her touch the watch at first. Instead, he gave her a box of screws and asked her to sort them by size.</p>
          <p>"This is boring," she complained on the third afternoon.</p>
          <p>"It is supposed to be," Mr. Abernathy replied without looking up. "A clockmaker who cannot be bored will never be careful. And a clockmaker who is not careful will never be a clockmaker at all."</p>
          <p>Slowly, Emma began to understand. Every tiny wheel had a purpose. Every spring stored a little bit of energy and released it at exactly the right moment. Nothing in a clock was decoration; everything was a decision.</p>
          <empty-line/>
          <p>One evening, while they were cleaning a cuckoo clock, Mr. Abernathy hummed an old rhyme:</p>
          <poem>
            <stanza>
              <v>Wind me up and set me right,</v>
              <v>I will keep you company through the night;</v>
              <v>Treat me gently, keep me clean,</v>
              <v>And I will mark each hour between.</v>
            </stanza>
          </poem>
          <p>Emma wrote the rhyme in her notebook. She did not know yet that she would remember it for the rest of her life.</p>
        </section>
        <section>
          <title><p>Chapter Three</p><p>The Watch Wakes Up</p></title>
          <p>Six weeks later, Mr. Abernathy placed her grandfather's watch on the workbench in front of her.</p>
          <p>"Today," he said, "you will repair it yourself. I will only watch. And I promise not to say anything, unless you are about to do something truly terrible."</p>
          <p>Emma's fingers were trembling, but she remembered everything she had learned. She cleaned the gears, replaced a tiny broken spring, and put each piece back exactly where it belonged. It took her almost three hours.</p>
          <p>When she finally closed the case, the shop was silent. Then, very softly, the watch began to tick.</p>
          <p>Emma laughed out loud, and for a moment she thought that all the clocks in the shop were ticking together, at the same time, for the very first time.</p>
          <p>"Well," said Mr. Abernathy, taking off his glasses. "It seems I finally have an apprentice."</p>
        </section>
      </body>
    </FictionBook>
    """
}
