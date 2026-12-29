/* demo/widget.cpp — implementation of the sample C++17 library */
#include "widget.hpp"
#include <cmath>
#include <sstream>
#include <stdexcept>

namespace demo {

Vec2::Vec2() : x(0.0), y(0.0) {}
Vec2::Vec2(double x_, double y_) : x(x_), y(y_) {}

double Vec2::Length() const {
    return std::sqrt(x * x + y * y);
}

double Vec2::Dot(const Vec2 &other) const {
    return x * other.x + y * other.y;
}

Vec2 Vec2::Added(const Vec2 &other) const {
    return Vec2(x + other.x, y + other.y);
}

Vec2 Vec2::UnitX() {
    return Vec2(1.0, 0.0);
}

static int g_greeter_live = 0;

Greeter::Greeter(const std::string &prefix) : prefix_(prefix) {
    ++g_greeter_live;
}

Greeter::~Greeter() {
    --g_greeter_live;
}

std::string Greeter::Greet() const {
    return prefix_ + ", world!";
}

std::string Greeter::Greet(const std::string &who) const {
    return prefix_ + ", " + who + "!";
}

std::string Greeter::Greet(Color c) const {
    switch (c) {
    case Color::Red:   return prefix_ + " [red]";
    case Color::Green: return prefix_ + " [green]";
    case Color::Blue:  return prefix_ + " [blue]";
    }
    return prefix_ + " [?]";
}

int Greeter::Risky(int x) const {
    if (x < 0) {
        throw std::runtime_error(prefix_ + ": negative input not allowed");
    }
    return x * 2;
}

int Greeter::LiveCount() {
    return g_greeter_live;
}

Circle::Circle(double r) : r_(r) {}
double Circle::Area() const { return 3.14159265358979323846 * r_ * r_; }
std::string Circle::Name() const { return "Circle"; }
double Circle::Radius() const { return r_; }

Rect::Rect(double w, double h) : w_(w), h_(h) {}
double Rect::Area() const { return w_ * h_; }
std::string Rect::Name() const { return "Rect"; }

int add(int a, int b) { return a + b; }
double add(double a, double b) { return a + b; }

std::string describe_shape(const Shape &s) {
    std::ostringstream oss;
    oss.setf(std::ios::fixed);
    oss.precision(2);
    oss << s.Name() << "(area=" << s.Area() << ")";
    return oss.str();
}

double checked_div(double a, double b) {
    if (b == 0.0) {
        throw std::invalid_argument("division by zero in C++");
    }
    return a / b;
}

} /* namespace demo */
