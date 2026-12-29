/* demo/widget.hpp — sample C++17 library exercising classes, RAII, std::string,
 * overloads, enums, polymorphism, namespaces, and C++ exceptions. */
#pragma once

#include <string>
#include <string_view>

namespace demo {

enum class Color {
    Red = 1,
    Green = 2,
    Blue = 3
};

struct Vec2 {
    double x;
    double y;

    Vec2();
    Vec2(double x_, double y_);

    double Length() const;
    double Dot(const Vec2 &other) const;
    Vec2 Added(const Vec2 &other) const;
    static Vec2 UnitX();
};

class Greeter {
public:
    Greeter(const std::string &prefix);
    ~Greeter();

    std::string Greet() const;
    std::string Greet(const std::string &who) const;
    std::string Greet(Color c) const;
    int Risky(int x) const;

    static int LiveCount();

private:
    std::string prefix_;
};

class Shape {
public:
    virtual ~Shape() = default;
    virtual double Area() const = 0;
    virtual std::string Name() const = 0;
};

class Circle : public Shape {
public:
    Circle(double r);
    double Area() const override;
    std::string Name() const override;
    double Radius() const;

private:
    double r_;
};

class Rect : public Shape {
public:
    Rect(double w, double h);
    double Area() const override;
    std::string Name() const override;

private:
    double w_, h_;
};

/* Overloaded namespace free functions */
int add(int a, int b);
double add(double a, double b);

/* Polymorphic C++ consumer + exception-throwing free function */
std::string describe_shape(const Shape &s);
double checked_div(double a, double b);

} /* namespace demo */
