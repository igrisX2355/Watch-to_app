const quickReactions = ['🔥', '❤️', '😂', '👏', '👍', '😮', '🎉'];

const reactionPacks = {
  'Stickers': '😂 😍 😮 😎 😭 😡',
  'Cinema': '🍿 🎥 🎬 🎞️ 🎟️ 🏆 👏 🤌 🔥 👀 💯 😱 🤯 🫣 🥱 💀 🎭 📽️ 👍 🎉',
  'Desi': '🪔 🪷 🦚 🪈 🥁 🛺 🏏 🥭 🫓 🍛 ☕ 🙏 🧿 💃 🕺 🧡 🤍 💚',
  'Afterglow': '💖 💜 🫶 🥹 💌 🦋 🌙 ⭐ 🌸 💫 🧸 💗 🥰 😘 💘 ❤️‍🔥 🌹 💞 ❤️ ✨',
  'Chaos': '🤡 🫠 🥴 🫡 👽 👾 🛸 ⚡ 🧨 🫨 🤪 😵‍💫 👻 🥶 🗿 😈 🤨 🤣 🥳',
};

String canonicalReaction(String emoji) => emoji == '❤' ? '❤️' : emoji;
