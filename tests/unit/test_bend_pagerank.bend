// Bend test entry: reads a tiny graph and prints pagerank JSON
import pagerank

fn main() -> Unit {
  let nodes = ["a","b","c","d"]
  let edges = [("a","b"),("b","c"),("c","a"),("c","d")]
  let pr = pagerank::pagerank(nodes, edges, 0.85, 30)
  println(pagerank::to_json(pr))
}
