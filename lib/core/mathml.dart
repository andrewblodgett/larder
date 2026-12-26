/// MathML to TeX, for the math typesetter, which reads only TeX.
///
/// MathML is how MathJax 3 keeps a formula readable to screen readers beside
/// what it draws, and how some sites write math outright. Most of it maps
/// straight onto TeX: a superscript, a fraction, a root. What has no TeX
/// counterpart here keeps its text, so a formula always says something.
library;

import 'package:html/dom.dart' as dom;

/// The TeX for the MathML [math] element (or any element of it).
String texFromMathMl(dom.Element math) {
  // A formula written in TeX first often keeps it.
  final annotation = math.querySelector('annotation[encoding="application/x-tex"]');
  if (annotation != null) return annotation.text.trim();
  return _tex(math).trim();
}

String _tex(dom.Node node) {
  if (node is dom.Text) return _escape(node.text.trim());
  if (node is! dom.Element) return '';
  final children = node.children;
  String part(int index) => index < children.length ? _group(children[index]) : '{}';
  switch (node.localName) {
    case 'msup':
      return '${part(0)}^${part(1)}';
    case 'msub':
      return '${part(0)}_${part(1)}';
    case 'msubsup':
      return '${part(0)}_${part(1)}^${part(2)}';
    case 'mfrac':
      return '\\frac${part(0)}${part(1)}';
    case 'msqrt':
      return '\\sqrt{${_all(node)}}';
    case 'mroot':
      final index = children.length > 1 ? _tex(children[1]) : '';
      return '\\sqrt[$index]${part(0)}';
    case 'mover':
      final accent = children.length > 1 ? _accents[children[1].text.trim()] : null;
      return accent == null ? '\\overset${part(1)}${part(0)}' : '$accent${part(0)}';
    case 'munder':
      return '\\underset${part(1)}${part(0)}';
    case 'munderover':
      return '${part(0)}_${part(1)}^${part(2)}';
    case 'mtext':
      return '\\text{${_escape(node.text)}}';
    case 'mspace':
      return r'\ ';
    case 'annotation' || 'annotation-xml':
      return '';
    case 'semantics':
      // The first child is the formula; the rest are annotations.
      return children.isEmpty ? '' : _tex(children.first);
    case 'mi':
      return _identifier(node.text.trim());
    case 'mn' || 'mo':
      return _symbol(node.text.trim());
    case 'mtable':
      return '\\begin{matrix}${children.map(_tex).join(r' \\ ')}\\end{matrix}';
    case 'mtr' || 'mlabeledtr':
      return children.map(_tex).join(' & ');
    case 'mfenced':
      final attributes = node.attributes;
      final separator = _symbol((attributes['separators'] ?? ',').trim());
      final open = _symbol(attributes['open'] ?? '('), close = _symbol(attributes['close'] ?? ')');
      return '$open${children.map(_tex).join(separator)}$close';
    default: // math, mrow, mstyle, mpadded and the rest: their parts in a row
      return _all(node);
  }
}

String _all(dom.Element element) => element.nodes.map(_tex).join(' ').trim();

/// [element] as one TeX argument.
String _group(dom.Element element) => '{${_tex(element)}}';

/// A name: one letter is a variable, set in italics, while a longer one is a
/// function's (sin, log), set upright.
String _identifier(String text) => text.length > 1 && RegExp(r'^[A-Za-z]+$').hasMatch(text)
    ? '\\operatorname{$text}'
    : _symbol(text);

/// What TeX writes as a command, the rest as it is.
String _symbol(String text) => _symbols[text] ?? _escape(text);

String _escape(String text) => text.replaceAllMapped(
  RegExp(r'[{}%#&$_^\\]'),
  (match) => switch (match[0]!) {
    r'\' => r'\backslash ',
    // \^ would put a hat on what follows.
    '^' => r'\text{\textasciicircum}',
    final character => '\\$character',
  },
);

/// The marks set over a symbol that TeX has commands for.
const _accents = {
  '^': r'\hat', 'ˆ': r'\hat', '~': r'\tilde', '˜': r'\tilde', '¯': r'\bar', '‾': r'\bar', //
  '→': r'\vec', '⃗': r'\vec', '˙': r'\dot', '¨': r'\ddot',
};

const _symbols = {
  '−': '-', '×': r'\times ', '·': r'\cdot ', '⋅': r'\cdot ', '÷': r'\div ', '±': r'\pm ',
  '≤': r'\le ', '≥': r'\ge ', '≠': r'\ne ', '≈': r'\approx ', '∼': r'\sim ', '≡': r'\equiv ',
  '→': r'\to ', '←': r'\leftarrow ', '⇒': r'\Rightarrow ', '⇔': r'\Leftrightarrow ',
  '∞': r'\infty ', '∑': r'\sum ', '∏': r'\prod ', '∫': r'\int ', '∂': r'\partial ',
  '∇': r'\nabla ', '∈': r'\in ', '∉': r'\notin ', '⊂': r'\subset ', '⊆': r'\subseteq ',
  '∪': r'\cup ', '∩': r'\cap ', '∅': r'\emptyset ', '∀': r'\forall ', '∃': r'\exists ',
  '¬': r'\neg ', '∧': r'\wedge ', '∨': r'\vee ', '…': r'\ldots ', '⋯': r'\cdots ',
  'α': r'\alpha ', 'β': r'\beta ', 'γ': r'\gamma ', 'δ': r'\delta ', 'ε': r'\varepsilon ',
  'ϵ': r'\epsilon ', 'ζ': r'\zeta ', 'η': r'\eta ', 'θ': r'\theta ', 'ι': r'\iota ',
  'κ': r'\kappa ', 'λ': r'\lambda ', 'μ': r'\mu ', 'ν': r'\nu ', 'ξ': r'\xi ', 'π': r'\pi ',
  'ρ': r'\rho ', 'σ': r'\sigma ', 'τ': r'\tau ', 'υ': r'\upsilon ', 'φ': r'\varphi ',
  'ϕ': r'\phi ', 'χ': r'\chi ', 'ψ': r'\psi ', 'ω': r'\omega ', 'Γ': r'\Gamma ',
  'Δ': r'\Delta ', 'Θ': r'\Theta ', 'Λ': r'\Lambda ', 'Ξ': r'\Xi ', 'Π': r'\Pi ',
  'Σ': r'\Sigma ', 'Φ': r'\Phi ', 'Ψ': r'\Psi ', 'Ω': r'\Omega ',
  '{': r'\{', '}': r'\}', '⁡': '', '⁢': '', // function application, invisible times
};
