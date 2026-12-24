use std::{collections::BTreeSet, env, fs, path::PathBuf};
use syn::{Attribute, ImplItem, Item, Meta, TraitItem, Type, Visibility};

fn public(vis: &Visibility) -> bool {
    matches!(vis, Visibility::Public(_))
}

fn test_only(attrs: &[Attribute]) -> bool {
    attrs.iter().any(|a| {
        a.path().is_ident("cfg") && matches!(&a.meta, Meta::List(m) if m.tokens.to_string()=="test")
    })
}

fn collect(src: &str) -> syn::Result<Vec<String>> {
    let parsed = syn::parse_file(src)?;
    let mut exposed = BTreeSet::new();
    let mut api = BTreeSet::new();
    for item in &parsed.items {
        match item {
            Item::Struct(s) if public(&s.vis) && !test_only(&s.attrs) => {
                exposed.insert(s.ident.to_string());
            }
            Item::Enum(en) if public(&en.vis) && !test_only(&en.attrs) => {
                exposed.insert(en.ident.to_string());
            }
            Item::Trait(t) if public(&t.vis) && !test_only(&t.attrs) => {
                for f in &t.items {
                    if let TraitItem::Fn(fun) = f {
                        if !test_only(&fun.attrs) {
                            api.insert(format!("{}::{}", t.ident, fun.sig.ident));
                        }
                    }
                }
            }
            Item::Fn(f) if public(&f.vis) && !test_only(&f.attrs) => {
                api.insert(f.sig.ident.to_string());
            }
            _ => {}
        }
    }
    for item in &parsed.items {
        if let Item::Impl(implementation) = item {
            if implementation.trait_.is_some() || test_only(&implementation.attrs) {
                continue;
            }
            let Type::Path(ty) = implementation.self_ty.as_ref() else {
                continue;
            };
            let owner = ty.path.segments.last().unwrap().ident.to_string();
            for f in &implementation.items {
                if let ImplItem::Fn(fun) = f {
                    if public(&fun.vis) && !test_only(&fun.attrs) {
                        if exposed.contains(&owner) {
                            api.insert(format!("{}::{}", owner, fun.sig.ident));
                        } else {
                            eprintln!(
                                "Not declared as a public type in this file: {}::{}",
                                owner, fun.sig.ident
                            );
                        }
                    }
                }
            }
        }
    }
    Ok(api.into_iter().collect())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    for input in env::args_os().skip(1) {
        let path = PathBuf::from(input);
        let module = path
            .file_stem()
            .and_then(|s| s.to_str())
            .ok_or("invalid filename")?;
        let src = fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?;
        for operation in collect(&src).map_err(|e| format!("{}: {e}", path.display()))? {
            println!("{module}::{operation}");
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn explicit_surface_only() {
        let src = r#"
            pub struct A<T>(T);
            struct Hidden;
            pub fn build() {}
            pub(crate) fn local() {}
            pub trait Visible {
                fn required(&self);
                fn defaulted(&self) {}
            }
            trait Private { fn force(); }
            impl<T> A<T> {
                pub fn call(&self) {}
                pub(crate) fn helper() {}
                fn concealed() {}
                #[cfg(feature="profile")] pub fn alternate() {}
                #[cfg(not(feature="profile"))] pub fn alternate() {}
                #[cfg(test)] pub fn test_only() {}
            }
            impl<T> Visible for A<T> { fn required(&self) {} }
            impl Hidden { pub fn not_reachable() {} }
            #[cfg(test)] mod tests { pub fn mock() {} }
        "#;
        assert_eq!(
            collect(src).unwrap(),
            [
                "A::alternate",
                "A::call",
                "Visible::defaulted",
                "Visible::required",
                "build"
            ]
        );
    }
}
