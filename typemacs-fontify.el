;;; typemacs-fontify.el --- Keep tree-sitter highlighting in step  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Typemacs contributors
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Typst delimiters reach far: an unclosed `$` turns every following paragraph
;; into math, so closing the formula must repaint everything in between.  Only
;; the tree-sitter changed ranges describe that span, and Emacs turns them into
;; "needs refontification" markers from `pre-redisplay-functions`
;; (`treesit--pre-redisplay`).
;;
;; `treesit-parser-changed-regions` answers once per reparse, and Typst commands
;; reparse while they run: `electric-indent-mode` on `$`, `[`, `(`, Eglot
;; queries, Imenu, and so on.  Whoever parses first consumes the ranges, so the
;; markers are never set.  jit-lock then refontifies only the edited lines, and
;; text whose old parse no longer applies keeps its stale faces until it is
;; edited again -- for example a paragraph keeps the error colour of an unclosed
;; formula long after the formula was closed.
;;
;; `typemacs-fontify-mode` marks the changed ranges from
;; `after-change-functions`, before the rest of the command can parse.
;;
;; This is a display repair, not part of the preview protocol.  The underlying
;; Emacs problem is that the changed ranges of a reparse survive for only one
;; caller; recording them where the parser reparses would fix every
;; tree-sitter mode.

;;; Code:

(require 'treesit)

(defcustom typemacs-repair-fontification t
  "Whether to repair tree-sitter fontification after structural edits.
When non-nil, `typemacs-fontify-mode` marks the ranges whose parse tree
changed for refontification, so Typst text far from the edit keeps the
colours of its current syntax."
  :type 'boolean
  :group 'typemacs)

(declare-function treesit-parser-changed-regions "treesit" (parser))

(defun typemacs-fontify--parser ()
  "Return the current buffer's primary tree-sitter parser, if any."
  (and (boundp 'treesit-primary-parser)
       (symbol-value 'treesit-primary-parser)))

(defun typemacs-fontify--mark (beg end)
  "Request refontification of the buffer text between BEG and END."
  (with-silent-modifications
    (put-text-property beg end 'fontified nil)))

(defun typemacs-fontify--top-level-range (position)
  "Return the buffer range of the top-level node around POSITION.
The value is a cons of positions, or nil when the buffer has no parser."
  (when-let* ((node (treesit-node-at position)))
    (while (treesit-node-parent node)
      (setq node (treesit-node-parent node)))
    (cons (treesit-node-start node) (treesit-node-end node))))

(defun typemacs-fontify--after-change (beg end _old-length)
  "Mark the text whose parse tree changed around BEG and END."
  (when-let* ((parser (typemacs-fontify--parser)))
    (if (fboundp 'treesit-parser-changed-regions)
        (dolist (range (treesit-parser-changed-regions parser))
          (typemacs-fontify--mark (car range) (cdr range)))
      ;; Emacs 29 and 30 report no changed ranges: refontify the enclosing
      ;; top-level construct on both sides of the edit instead.
      (dolist (position (list (max (point-min) (1- beg))
                              (min (point-max) end)))
        (when-let* ((range (typemacs-fontify--top-level-range position)))
          (typemacs-fontify--mark (car range) (cdr range)))))))

;;;###autoload
(define-minor-mode typemacs-fontify-mode
  "Repair Typst tree-sitter fontification after edits.
Typst delimiters such as `$` change the syntax of text far from the edited
line.  With this mode the ranges whose parse tree changed are marked for
refontification before the command can reparse, so those distant lines do not
keep stale faces.  Enable it from `typst-ts-mode-hook`; `typemacs-setup`
does that.  See `typemacs-repair-fontification`."
  :lighter nil
  (if typemacs-fontify-mode
      (when (and typemacs-repair-fontification (typemacs-fontify--parser))
        (add-hook 'after-change-functions #'typemacs-fontify--after-change nil t))
    (remove-hook 'after-change-functions #'typemacs-fontify--after-change t)))

(provide 'typemacs-fontify)
;;; typemacs-fontify.el ends here
